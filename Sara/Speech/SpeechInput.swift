import Foundation

/// The only way in: every phrase for Sara comes out of `onPhrase`, whichever microphone heard it.
/// It knows nothing about where her voice goes, that is `SpeechOutput`.
@MainActor @Observable final class SpeechInput {
    @ObservationIgnored var onPhrase: ((Phrase) -> Void)?
    /// A microphone heard Sara's name and takes down a phrase.
    @ObservationIgnored var onWake: ((Microphone) -> Void)?

    private let device: Voice
    private let echo = EchoSatellite.shared
    private var microphones: [Microphone] { [device, echo] }
    private var active: Microphone? { microphones.first { $0.listening } }

    var listening: Bool { active != nil }
    /// The phrase heard so far.
    var text: String { active?.text ?? "" }

    init(device: Voice) {
        self.device = device
    }

    /// The microphones write down a phrase live, which tells when it ends. Here its sound is recognized once more,
    /// by a better model when there is one, the same for every microphone.
    private func hand(_ phrase: Phrase, take: Take, name: String?) {
        // GigaAM knows Russian and English.
        guard ["ru", "en"].contains(Locale(identifier: SpeechLanguage.code).language.languageCode?.identifier) else { hand(phrase); return }
        Task {
            var phrase = phrase
            if let heard = await GigaAM.shared.transcribe(take) {
                let better = SpokenCommand.text(in: heard, hint: phrase.text, name: name, echo: take.echo)
                Log.write("[giga] heard: \(heard) | live: \(phrase.text) | took: \(better.isEmpty ? "live" : better)")
                if !better.isEmpty { phrase.text = better }
            }
            hand(phrase)
        }
    }

    private func hand(_ phrase: Phrase) {
        guard !phrase.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        onPhrase?(phrase)
    }

    /// Connects the microphones that the settings ask for. `asleep`: none.
    func connect(asleep: Bool) {
        // Here and not in init: SwiftUI may build a second, unused SpeechInput, and the Echo is shared.
        device.onPushToTalkEnd = { [weak self, unowned device] in self?.hand(Phrase(text: $0, source: .heard(device)), take: $1, name: nil) }
        // A tap on this device's microphone wins over the Echo.
        echo.isTaken = { [weak device] in device?.listening ?? false }
        echo.onWake = { [weak self, unowned echo] in self?.onWake?(echo) }
        echo.onCommand = { [weak self, unowned echo] in self?.hand(Phrase(text: $0, source: .heard(echo, request: $2), followUp: $3), take: $1, name: $3 ? nil : String(localized: "Sara")) }
        Task { await GigaAM.shared.load() }
        let d = UserDefaults.standard
        let address = (d.string(forKey: "echoAddress") ?? "").trimmingCharacters(in: .whitespaces)
        echo.use(asleep ? "" : address)
        // With an Echo, only the Echo listens for the name: two microphones would compete for the same phrase.
        guard d.object(forKey: "wakeEnabled") as? Bool ?? true, !asleep, address.isEmpty else { device.stopListening(); return }
        let word = (d.string(forKey: "wakeWord") ?? "").trimmingCharacters(in: .whitespaces)
        let name = word.isEmpty ? String(localized: "Sara") : word
        Task {
            await device.listen(for: name,
                                onWake: { [weak self, unowned device] in self?.onWake?(device) },
                                onCommand: { [weak self, unowned device] in self?.hand(Phrase(text: $0, source: .heard(device), followUp: $2), take: $1, name: $2 ? nil : name) })
        }
    }

    /// The microphone button: ends the phrase being taken down, or starts one on this device.
    func toggle() {
        if let active { active.finishPhrase() } else { start() }
    }

    /// Takes down a phrase now, without the name.
    func start() { Task { await device.start() } }

    func type(_ text: String) { hand(Phrase(text: text, source: .typed)) }
    func schedule(_ command: String) { hand(Phrase(text: command, source: .scheduled)) }

    func working(on source: Phrase.Source) {
        if case .heard(let microphone, let request) = source { microphone.working(on: request) }
    }

    func done(_ source: Phrase.Source, _ outcome: Sara.Outcome, followUp seconds: Double = 0) {
        if case .heard(let microphone, let request) = source { microphone.done(request, outcome, followUp: seconds) }
    }

    func endConversation() { microphones.forEach { $0.endConversation() } }
}
