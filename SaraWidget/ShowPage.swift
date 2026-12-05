import AppIntents

/// An arrow in the widget: the next or previous page of the list.
struct ShowPage: AppIntent {
    static let title: LocalizedStringResource = "Page"
    @Parameter(title: "List") var list: String
    @Parameter(title: "Page") var page: Int

    init() {}

    init(list: String, page: Int) {
        self.list = list
        self.page = page
    }

    func perform() async throws -> some IntentResult {
        WidgetStore.setPage(page, of: list)
        return .result()
    }
}
