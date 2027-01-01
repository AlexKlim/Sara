/// The sound of one phrase, for a second, better recognition when the phrase is over.
struct Take: Sendable {
    /// Recognition takes up to 30 s: of a longer phrase the end is kept.
    static let longest = 30.0

    private(set) var samples: [Float] = []
    private(set) var rate = 16_000.0
    /// Words Sara was saying at the time.
    var echo: Set<String> = []

    mutating func append(_ new: UnsafeBufferPointer<Float>, rate: Double) {
        if rate != self.rate { samples = []; self.rate = rate }
        samples.append(contentsOf: new)
        // Cut rarely: a long follow-up window would move the whole array with every buffer.
        if Double(samples.count) > (Self.longest + 5) * rate { samples.removeFirst(samples.count - Int(Self.longest * rate)) }
    }
}
