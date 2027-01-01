import Foundation
import SwiftData

/// What happens between a phrase and its answer: takes phrases from `input`, one at a time, gives them to Sara
/// and sends her words to `output`. It doesn't know which microphone or speaker is connected.
@MainActor @Observable final class Conversation {
    let sara = Sara()
    let input: SpeechInput
    let output: SpeechOutput
    /// The dialog is on screen.
    var open = false
    /// The user started talking.
    @ObservationIgnored var onWake: (() -> Void)?

    @ObservationIgnored private let home: Home
    @ObservationIgnored private let music: MusicPause
    @ObservationIgnored private var context: ModelContext?
    /// The phrase Sara is working on, so the user can barge in and add to it.
    @ObservationIgnored private var inFlight: (task: Task<Sara.Outcome, Never>, phrase: Phrase)?
    /// A phrase said while Sara was already acting or answering: handled right after her.
    @ObservationIgnored private var queued: Phrase?

    var speaking: Bool { output.speaking }
    /// Nobody talks and Sara has nothing to do.
    var quiet: Bool { !input.listening && !sara.busy && !output.speaking && queued == nil }

    init(home: Home) {
        self.home = home
        music = MusicPause(home: home)
        // One audio engine for this device's microphone and speaker.
        let device = Voice()
        input = SpeechInput(device: device)
        output = SpeechOutput(device: device, home: home)
    }

    func start(in context: ModelContext) {
        self.context = context
        input.onPhrase = { [weak self] in self?.respond(to: $0) }
        input.onWake = { [weak self] in self?.woke($0) }
        connect()
    }

    /// Connects microphones after a change of the settings.
    func connect() { input.connect(asleep: home.saraAsleep) }

    func close() { input.endConversation() }

    private func woke(_ microphone: Microphone) {
        if !microphone.showsListening, UserDefaults.standard.bool(forKey: "wakeChime") { output.chime() }
        onWake?()
        // While a speaker reads Sara's own reply it is "playing" too, and that is not music.
        if !output.speaking, let context { music.begin(in: context) { [weak self] in self?.quiet ?? true } }
        open = true
        output.interrupt()
    }

    private func respond(to phrase: Phrase) {
        guard let context else { return }
        let source = phrase.source
        // A scheduled command doesn't wake the panel.
        if !source.scheduled { PowerSaver.shared.activity() }
        var phrase = phrase
        let previous = inFlight
        if sara.busy {
            // A single word without the wake word while Sara works is most likely noise or the TV, not an addition.
            if phrase.followUp, phrase.text.split(separator: " ").count < 2 { return }
            // Barge-in: Sara has not acted or answered yet, so cancel and send both phrases as one.
            // Otherwise the phrase waits for her to finish: redoing the request could repeat an action.
            guard sara.canInterrupt, let previous else {
                queued = queued.map { phrase.added(to: $0) } ?? phrase
                return
            }
            previous.task.cancel()
            phrase = phrase.added(to: previous.phrase)
        }
        let answer = output.answer(to: source)
        let task = Task { [phrase, sara, output, music] in
            _ = await previous?.task.value // a cancelled request cleans up first
            await music.settle()
            let note = source.scheduled ? Sara.scheduledNote : music.note(for: sara.chatID)
            let outcome = await sara.ask(phrase.text, in: context, speak: { output.say($0, in: answer) }, bySentence: answer.bySentence,
                                         withoutWakeWord: phrase.followUp, note: note)
            if !source.scheduled, note != nil { music.told(sara.chatID) }
            return outcome
        }
        inFlight = (task, phrase)
        input.working(on: source)
        Task {
            let outcome = await task.value
            if let next = queued {
                queued = nil
                // The next phrase may come from another microphone: this one must not stay open.
                input.done(source, .interrupted)
                respond(to: next)
                return
            }
            if outcome == .answered { await output.finish(answer) }
            input.done(source, outcome, followUp: UserDefaults.standard.object(forKey: "followUpSeconds") as? Double ?? 20)
            if outcome == .ended, source.spoken { open = false }
        }
    }
}
