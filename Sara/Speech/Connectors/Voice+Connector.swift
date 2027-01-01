import Foundation

/// This device's microphone and speaker. One object: they share an audio engine, which cancels Sara's voice
/// from what the microphone hears.
extension Voice: Microphone, Speaker {
    var showsListening: Bool { false }

    func finishPhrase() {
        let phrase = stop()
        onPushToTalkEnd?(phrase)
    }

    func working(on request: Int) { keepListening() }

    func done(_ request: Int, _ outcome: Sara.Outcome, followUp seconds: Double) {
        switch outcome {
        case .answered: followUp(for: seconds)
        case .ignored: restoreFollowUp()
        case .ended: endFollowUp()
        case .interrupted: break
        }
    }

    func endConversation() {
        cancelPushToTalk()
        endFollowUp()
    }

    func takesSentences(of answer: SpeechOutput.Answer?) -> Bool { true }

    func say(_ phrase: String, in answer: SpeechOutput.Answer?, failed: @escaping @MainActor () -> Void) {
        say(phrase, token: answer?.token)
    }

    func finish(_ answer: SpeechOutput.Answer) async {
        // The voice starts a moment after the text is ready.
        if answer.spoke { try? await Task.sleep(for: .seconds(1)) }
        while speaking { try? await Task.sleep(for: .seconds(0.3)) }
    }
}
