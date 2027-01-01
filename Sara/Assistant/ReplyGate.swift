/// Holds back what Claude writes until it is clear that it is the answer.
/// Text followed by a tool call is a note to itself, sometimes in English, and the user must not hear it.
struct ReplyGate {
    /// A text this long is an answer: waiting for its end would only delay the voice.
    static let answerLength = 600

    /// The last text that turned out to be a note.
    private(set) var note = ""
    private var held = ""
    private var open = false

    /// A new response from Claude starts.
    mutating func start() {
        held = ""
        open = false
    }

    /// Returns the text that may be shown and spoken now.
    mutating func add(_ text: String) -> String {
        held += text
        if held.count >= Self.answerLength { open = true }
        return open ? release() : ""
    }

    /// Claude calls a tool. Returns the length of the note it wrote before that.
    mutating func toolCall() -> Int {
        let length = held.count
        if length > 0 { note = held }
        held = ""
        return length
    }

    /// The response ended without a tool call after the held text, so it is the answer.
    mutating func release() -> String {
        defer { held = "" }
        return held
    }
}
