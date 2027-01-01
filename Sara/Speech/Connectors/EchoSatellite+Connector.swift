import Foundation

extension EchoSatellite: Microphone, Speaker {
    /// Its light ring.
    var showsListening: Bool { true }

    func finishPhrase() { finish() }

    /// It listens for the name all the time a request is open.
    func working(on request: Int) {}

    func done(_ request: Int, _ outcome: Sara.Outcome, followUp seconds: Double) {
        switch outcome {
        case .answered: followUp(request, for: seconds)
        case .ignored: followUp(request, for: nil)
        case .ended, .interrupted: end(request)
        }
    }

    func endConversation() { stopListening() }

    func takesSentences(of answer: SpeechOutput.Answer?) -> Bool { answer?.request(on: self) != nil }

    /// What was said to the Echo is answered inside the same request.
    func say(_ phrase: String, in answer: SpeechOutput.Answer?, failed: @escaping @MainActor () -> Void) {
        if let request = answer?.request(on: self) { say(phrase, request: request) } else if !announce(phrase) { failed() }
    }

    func finish(_ answer: SpeechOutput.Answer) async {
        if let request = answer.request(on: self) { await finishSpeaking(request: request) }
    }
}
