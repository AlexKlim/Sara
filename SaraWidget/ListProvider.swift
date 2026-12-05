import WidgetKit

struct ListProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ListEntry {
        ListEntry(date: .now, list: TodoList(id: "", name: String(localized: "Shopping")),
                  items: [WidgetItem(uid: "1", summary: String(localized: "Milk"), done: false), WidgetItem(uid: "2", summary: String(localized: "Bread"), done: true)],
                  pending: [:], page: 0, fresh: true)
    }

    func snapshot(for configuration: ListSettings, in context: Context) async -> ListEntry {
        context.isPreview ? placeholder(in: context) : await entry(configuration)
    }

    /// Home Assistant changes are pushed by the app while it runs; otherwise iOS asks again in about 15 minutes.
    func timeline(for configuration: ListSettings, in context: Context) async -> Timeline<ListEntry> {
        Timeline(entries: [await entry(configuration)], policy: .after(.now + 15 * 60))
    }

    private func entry(_ configuration: ListSettings) async -> ListEntry {
        var list = configuration.list
        if list == nil { list = await defaultList() }
        guard let list else { return ListEntry(date: .now, list: nil, items: [], pending: [:], page: 0, fresh: true) }
        let (items, fresh) = await WidgetStore.items(list.id)
        return ListEntry(date: .now, list: list, items: items, pending: WidgetStore.pending(list.id), page: WidgetStore.page(list.id), fresh: fresh)
    }

    /// Until a list is picked: the shopping list, else the first one. Offline, the shopping list from the cache.
    private func defaultList() async -> TodoList? {
        guard let lists = try? await WidgetStore.lists() else { return TodoList(id: "todo.shopping_list", name: String(localized: "Shopping")) }
        return (lists.first { $0.id == "todo.shopping_list" } ?? lists.first).map { TodoList(id: $0.id, name: $0.name) }
    }
}
