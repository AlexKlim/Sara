import AppIntents

struct HomeSwitchQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [HomeSwitch] {
        let switches = (try? await WidgetStore.switches()) ?? []
        return identifiers.map { id in HomeSwitch(id: id, name: switches.first { $0.id == id }?.name ?? id) }
    }

    func suggestedEntities() async throws -> [HomeSwitch] {
        try await WidgetStore.switches().map { HomeSwitch(id: $0.id, name: $0.name) }
    }
}
