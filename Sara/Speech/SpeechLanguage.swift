import AVFoundation

/// The language Sara listens and speaks in: chosen in Settings, else the device's.
enum SpeechLanguage {
    /// "ru-RU", or empty for the device language.
    static var chosen: String { UserDefaults.standard.string(forKey: "language") ?? "" }

    static var code: String { chosen.isEmpty ? AVSpeechSynthesisVoice.currentLanguageCode() : chosen }
}
