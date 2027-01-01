/// The command in a transcript of a whole take, which may also hold the TV before it, Sara's name and her own echo.
enum SpokenCommand {
    /// `hint`: the live transcript, already without the name. `name`: nil when the phrase came without it.
    /// `echo`: words Sara was saying at that time. Empty when nothing is left.
    static func text(in heard: String, hint: String, name: String?, echo: Set<String> = []) -> String {
        var said = Substring(name == nil ? sentences(of: heard, near: hint) : heard)
        if let name {
            if let match = exact(name, in: said) { said = said[match.upperBound...] } else {
                // A misheard name stands first, often as its own sentence: "Сар, включи", "Салют. Включи".
                said = Substring(sentences(of: heard, near: hint))
                if let first = said.firstRange(of: #/[\p{L}\p{N}]+/#), isMisheard(said[first], name: name) { said = said[first.upperBound...] }
            }
        }
        if !echo.isEmpty { said = Substring(said.split(separator: " ").filter { !echo.contains(word($0)) }.joined(separator: " ")) }
        return String(said).trimming { !$0.isLetter && !$0.isNumber && $0 != "°" && $0 != "%" }
    }

    private static func exact(_ name: String, in text: Substring) -> Range<Substring.Index>? {
        text.ranges(of: #/[\p{L}\p{N}]+/#).first { word(text[$0]) == word(Substring(name)) }
    }

    /// One letter off, or "салют": the assistant name GigaAM was trained with.
    private static func isMisheard(_ text: Substring, name: String) -> Bool {
        let a = Array(word(text)), b = Array(word(Substring(name)))
        if word(text) == "салют" { return true }
        guard abs(a.count - b.count) <= 1, a.count > 2 else { return false }
        var row = Array(0...b.count)
        for i in a.indices {
            var next = [i + 1]
            for j in b.indices { next.append(min(row[j + 1] + 1, next[j] + 1, row[j] + (a[i] == b[j] ? 0 : 1))) }
            row = next
        }
        return row[b.count] <= 1
    }

    /// The live transcript ends with the command, so the sentences around it that share no word with it are the TV.
    /// No shared word at all: the live transcript was wrong, everything stays.
    private static func sentences(of heard: String, near hint: String) -> String {
        var sentences = [""]
        for character in heard {
            sentences[sentences.count - 1].append(character)
            if ".?!…".contains(character) { sentences.append("") }
        }
        let said = words(hint)
        let hits = sentences.indices.filter { !words(sentences[$0]).isDisjoint(with: said) }
        guard let first = hits.first, let last = hits.last else { return heard }
        return sentences[first...last].joined()
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.split { !$0.isLetter && !$0.isNumber }.map(word))
    }

    private static func word(_ text: Substring) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

private extension String {
    func trimming(_ out: (Character) -> Bool) -> String {
        guard let first = firstIndex(where: { !out($0) }), let last = lastIndex(where: { !out($0) }) else { return "" }
        return String(self[first...last])
    }
}
