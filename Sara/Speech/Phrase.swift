/// Something said, typed or scheduled for Sara, wherever it came from.
@MainActor struct Phrase {
    enum Source {
        case typed
        /// A command the user set for now.
        case scheduled
        /// Said to a microphone. `request` is that microphone's number for the phrase.
        case heard(Microphone, request: Int = 0)

        /// A spoken phrase gets a spoken answer.
        var spoken: Bool { if case .heard = self { true } else { false } }
        var scheduled: Bool { if case .scheduled = self { true } else { false } }
    }

    var text: String
    let source: Source
    /// Heard without the wake word, so Sara may decide it was not for her.
    var followUp = false

    /// Said on top of an earlier phrase: both as one.
    func added(to earlier: Phrase) -> Phrase {
        Phrase(text: earlier.text + "\n" + text, source: source, followUp: earlier.followUp && followUp)
    }
}
