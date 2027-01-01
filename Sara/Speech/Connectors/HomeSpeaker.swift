import Foundation

/// A Home Assistant speaker, such as a Yandex Station. It doesn't tell when it has finished speaking.
@MainActor final class HomeSpeaker: Speaker {
    private let home: Home
    /// The chosen `media_player`. Empty: none.
    static var entity: String { (UserDefaults.standard.string(forKey: "speakerEntity") ?? "").trimmingCharacters(in: .whitespaces) }

    /// Unknown here: `SpeechOutput` estimates it.
    var speaking: Bool { false }

    init(home: Home) { self.home = home }

    /// It cuts itself off on every new phrase.
    func takesSentences(of answer: SpeechOutput.Answer?) -> Bool { false }

    func say(_ phrase: String, in answer: SpeechOutput.Answer?, failed: @escaping @MainActor () -> Void) {
        let entity = Self.entity
        Task {
            do { try await home.say(phrase, on: entity) } catch {
                Log.write("[speaker] \(entity) failed: \(error)")
                failed()
            }
        }
    }

    func finish(_ answer: SpeechOutput.Answer) async {}

    func stopSpeaking() {
        let entity = Self.entity
        Task { await home.stop(entity) }
    }
}
