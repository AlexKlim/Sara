import AppIntents

struct TodoListQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [TodoList] {
        let lists = (try? await WidgetStore.lists()) ?? []
        return identifiers.map { id in TodoList(id: id, name: lists.first { $0.id == id }?.name ?? id) }
    }

    func suggestedEntities() async throws -> [TodoList] {
        try await WidgetStore.lists().map { TodoList(id: $0.id, name: $0.name) }
    }
}
