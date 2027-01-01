import Foundation

/// The only way out: every sound Sara makes goes through `play` or `chime`, whichever speaker it comes from.
/// Whether she may make a sound is decided here, once, for all speakers.
@MainActor @Observable final class SpeechOutput {
    /// Her voice for one phrase of the user. The speaker is chosen at the start and stays for the whole answer.
    @MainActor final class Answer {
        let source: Phrase.Source
        /// Speech of this device with an older token is dropped.
        let token: Int?
        fileprivate let speaker: Speaker
        fileprivate(set) var spoke = false

        /// The number of the phrase, when it was said to `connector` itself.
        func request(on connector: AnyObject) -> Int? {
            if case .heard(let microphone, let request) = source, microphone === connector { request } else { nil }
        }
        var bySentence: Bool { speaker.takesSentences(of: self) }

        fileprivate init(source: Phrase.Source, speaker: Speaker, token: Int?) {
            self.source = source
            self.speaker = speaker
            self.token = token
        }
    }

    private let home: Home
    private let device: Voice
    private let homeSpeaker: HomeSpeaker
    private let echo = EchoSatellite.shared

    /// The speaker chosen in the settings.
    private var chosen: Speaker {
        switch VoiceOutput.current {
        case .device: device
        case .speaker: homeSpeaker
        case .echo: echo
        }
    }

    /// `device` also keeps the estimate for speakers that don't tell when they finish.
    var speaking: Bool { device.speaking || echo.speaking }
    /// Night: no sound at all.
    private var muted: Bool { NightMode.current.contains(.now) }
    var canAnnounce: Bool { !muted && !home.saraAsleep }

    init(device: Voice, home: Home) {
        self.device = device
        self.home = home
        homeSpeaker = HomeSpeaker(home: home)
        device.onStopExternal = { [weak self] in
            guard let self, self.chosen !== self.device else { return }
            self.chosen.stopSpeaking()
        }
    }

    /// Something nobody asked for, such as "the washing machine is done". While Sara is asleep only timers are said.
    func announce(_ phrase: String, evenAsleep: Bool = false) {
        guard evenAsleep || !home.saraAsleep else { return }
        play(phrase, in: nil)
    }

    /// A new answer: speech of an earlier, interrupted one is dropped. Silent scheduled work leaves speech playing.
    func answer(to source: Phrase.Source) -> Answer {
        Answer(source: source, speaker: chosen, token: source.scheduled ? nil : device.newSpeech())
    }

    /// Typed and scheduled phrases are answered in text only.
    func say(_ phrase: String, in answer: Answer) {
        guard answer.source.spoken else { return }
        play(phrase, in: answer)
    }

    /// Waits until the answer has been heard: then a microphone may listen on without taking down Sara's own words.
    func finish(_ answer: Answer) async {
        await answer.speaker.finish(answer)
        while device.speaking { try? await Task.sleep(for: .seconds(0.3)) }
    }

    /// The user said the name: Sara stops talking.
    func interrupt() {
        if device.speaking { device.stopSpeaking() }
    }

    /// Sara heard her name.
    func chime() {
        guard !muted else { return }
        device.chime()
    }

    /// If the chosen speaker fails, this device speaks.
    private func play(_ phrase: String, in answer: Answer?) {
        guard !muted else { Log.write("[speech] night, not said: \(phrase.count) characters"); return }
        answer?.spoke = true
        let speaker = answer?.speaker ?? chosen
        let phrase = Voice.speakable(phrase)
        // Another speaker's voice doesn't pass through this device: its microphone filters the words out instead,
        // for about as long as they take, 14 characters a second. The Echo tells itself when its own answer ends.
        if speaker !== device, answer?.request(on: speaker) == nil {
            device.speakingExternally(phrase, for: Double(phrase.count) / 14 + 1)
        }
        speaker.say(phrase, in: answer) { [device] in
            device.endExternal()
            device.say(phrase, token: answer?.token)
        }
    }
}
