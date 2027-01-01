/// A connector that plays Sara's voice. Whether she may speak now is decided before it, in `SpeechOutput`.
@MainActor protocol Speaker: AnyObject {
    var speaking: Bool { get }
    /// It takes an answer sentence by sentence. Otherwise it gets the whole answer at once.
    func takesSentences(of answer: SpeechOutput.Answer?) -> Bool
    /// Says a phrase of `answer`, or one nobody asked for (nil). Calls `failed` when it can't.
    func say(_ phrase: String, in answer: SpeechOutput.Answer?, failed: @escaping @MainActor () -> Void)
    /// Waits until everything it got for `answer` has been heard.
    func finish(_ answer: SpeechOutput.Answer) async
    func stopSpeaking()
}
