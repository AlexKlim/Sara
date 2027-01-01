/// A connector that hears: it takes down phrases and hands them to `SpeechInput`.
/// It doesn't know who answers them or where the answer sounds.
@MainActor protocol Microphone: AnyObject {
    /// A phrase is being taken down.
    var listening: Bool { get }
    /// The phrase heard so far.
    var text: String { get }
    /// It shows by itself that it heard the name, so it needs no chime.
    var showsListening: Bool { get }

    /// The user ended the phrase with a button.
    func finishPhrase()
    /// Sara works on `request`.
    func working(on request: Int)
    /// Sara is done with `request`: listen on for `seconds` without the name, or close.
    func done(_ request: Int, _ outcome: Sara.Outcome, followUp seconds: Double)
    /// The dialog was closed: only the name starts a phrase again.
    func endConversation()
}
