import AppIntents

/// The widget's settings: which list it shows.
struct ListSettings: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "List"
    @Parameter(title: "List") var list: TodoList?
}
