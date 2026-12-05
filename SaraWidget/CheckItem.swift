import AppIntents

/// A tap on an item in the widget: it is bought, or not bought after all.
struct CheckItem: AppIntent {
    static let title: LocalizedStringResource = "Check off"
    @Parameter(title: "List") var list: String
    @Parameter(title: "Item") var uid: String
    @Parameter(title: "Bought") var done: Bool

    init() {}

    init(list: String, uid: String, done: Bool) {
        self.list = list
        self.uid = uid
        self.done = done
    }

    func perform() async throws -> some IntentResult {
        await WidgetStore.check(uid, done: done, in: list)
        return .result()
    }
}
