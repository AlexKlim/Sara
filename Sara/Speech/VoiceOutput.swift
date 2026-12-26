import Foundation

/// Where Sara's voice comes from.
enum VoiceOutput: String {
    case device, speaker, echo

    static var current: VoiceOutput {
        let d = UserDefaults.standard
        return chosen(d.string(forKey: "voiceOutput") ?? "", speaker: d.string(forKey: "speakerEntity") ?? "", echo: d.string(forKey: "echoAddress") ?? "")
    }

    /// The saved choice. Without one, or when what it needs is not set up: the speaker, then the Echo, then this device.
    static func chosen(_ saved: String, speaker: String, echo: String) -> VoiceOutput {
        let hasSpeaker = !speaker.trimmingCharacters(in: .whitespaces).isEmpty
        let hasEcho = !echo.trimmingCharacters(in: .whitespaces).isEmpty
        switch VoiceOutput(rawValue: saved) {
        case .device: return .device
        case .speaker where hasSpeaker: return .speaker
        case .echo where hasEcho: return .echo
        default: return hasSpeaker ? .speaker : hasEcho ? .echo : .device
        }
    }
}
