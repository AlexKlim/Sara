// Self-check for VoiceOutput: the choice holds, and falls back when what it needs is not set up. Run from the repo root:
// swiftc -parse-as-library -o /tmp/voiceoutputcheck Sara/Speech/VoiceOutput.swift Checks/VoiceOutputCheck.swift && /tmp/voiceoutputcheck
@main
enum VoiceOutputCheck {
    static func main() {
        for choice in [VoiceOutput.device, .speaker, .echo] {
            precondition(VoiceOutput.chosen(choice.rawValue, speaker: "media_player.a", echo: "10.0.0.2") == choice)
        }
        precondition(VoiceOutput.chosen("", speaker: "media_player.a", echo: "10.0.0.2") == .speaker)
        precondition(VoiceOutput.chosen("", speaker: "", echo: "10.0.0.2") == .echo)
        precondition(VoiceOutput.chosen("speaker", speaker: " ", echo: "") == .device)
        precondition(VoiceOutput.chosen("echo", speaker: "media_player.a", echo: "") == .speaker)
        print("VoiceOutput: ok")
    }
}
