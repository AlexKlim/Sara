import Foundation
import Security

/// The widget's side of Home Assistant: the address and token from the app's keychain group, the last list it got
/// (a shop may have no connection), and items checked off without one.
enum WidgetStore {
    private static var defaults: UserDefaults? { .standard }

    struct NotConnected: Error {}

    /// Items of the list, bought ones last. Sends checks made offline first. Without a connection, the last list it got.
    static func items(_ list: String) async -> (items: [WidgetItem], fresh: Bool) {
        await sendPending(list)
        do {
            let reply = try await request("/api/services/todo/get_items?return_response", ["entity_id": list, "status": ["needs_action", "completed"]])
            let response = try JSONDecoder().decode(ItemsReply.self, from: reply)
            let all = (response.service_response[list]?.items ?? []).map { WidgetItem(uid: $0.uid, summary: $0.summary, done: $0.status == "completed") }
            let items = all.filter { !$0.done } + all.filter(\.done)
            if let data = try? JSONEncoder().encode(items) { defaults?.set(data, forKey: "items." + list) }
            return (items, true)
        } catch {
            let cached = defaults?.data(forKey: "items." + list).flatMap { try? JSONDecoder().decode([WidgetItem].self, from: $0) }
            return (cached ?? [], false)
        }
    }

    /// Items checked or unchecked here but not yet sent to Home Assistant: bought or not.
    static func pending(_ list: String) -> [String: Bool] {
        defaults?.dictionary(forKey: "pending." + list) as? [String: Bool] ?? [:]
    }

    /// The page the widget shows: it has no scrolling, only arrows.
    static func page(_ list: String) -> Int {
        defaults?.integer(forKey: "page." + list) ?? 0
    }

    static func setPage(_ page: Int, of list: String) {
        defaults?.set(page, forKey: "page." + list)
    }

    /// Marks the item at once, then tells Home Assistant if it can.
    static func check(_ uid: String, done: Bool, in list: String) async {
        defaults?.set(pending(list).merging([uid: done]) { $1 }, forKey: "pending." + list)
        await sendPending(list)
    }

    private static func sendPending(_ list: String) async {
        for (uid, done) in pending(list) {
            do {
                _ = try await request("/api/services/todo/update_item",
                                      ["entity_id": list, "item": uid, "status": done ? "completed" : "needs_action"])
                cache(uid, done: done, in: list)
            } catch let error as StatusError where error.code < 500 && error.code != 429 {
                // Home Assistant refused it, e.g. the item was removed elsewhere: nothing to retry.
            } catch {
                return
            }
            var left = pending(list)
            // A newer tap may have changed it while this one was sent.
            if left[uid] == done { left[uid] = nil }
            defaults?.set(left, forKey: "pending." + list)
        }
    }

    /// Keeps a sent check in the last list, so a failed read later does not undo it on screen.
    private static func cache(_ uid: String, done: Bool, in list: String) {
        guard let data = defaults?.data(forKey: "items." + list),
              let items = try? JSONDecoder().decode([WidgetItem].self, from: data) else { return }
        let updated = items.map { $0.uid == uid ? WidgetItem(uid: $0.uid, summary: $0.summary, done: done) : $0 }
        if let data = try? JSONEncoder().encode(updated) { defaults?.set(data, forKey: "items." + list) }
    }

    /// Until a list is picked in the settings: the shopping list, else the first one. Offline, the one it picked last.
    static func defaultList() async -> TodoList? {
        guard let lists = try? await lists() else {
            let id = defaults?.string(forKey: "defaultList") ?? "todo.shopping_list"
            return TodoList(id: id, name: defaults?.string(forKey: "defaultListName") ?? String(localized: "Shopping"))
        }
        guard let list = lists.first(where: { $0.id == "todo.shopping_list" }) ?? lists.first else { return nil }
        defaults?.set(list.id, forKey: "defaultList")
        defaults?.set(list.name, forKey: "defaultListName")
        return TodoList(id: list.id, name: list.name)
    }

    /// The to-do lists of Home Assistant, for the widget's settings.
    static func lists() async throws -> [(id: String, name: String)] {
        try await entities(["todo"])
    }

    /// What a Control Center toggle may turn on and off. Never locks, covers or anything else.
    private static let switchDomains: Set<String> = ["switch", "light", "input_boolean", "fan"]

    /// The lights and switches of the app's panel, in its order. A tile without its own name takes Home Assistant's.
    static func switches() async throws -> [(id: String, name: String)] {
        let shared = (try? JSONDecoder().decode([[String]].self, from: Data(secret("widgetSwitches").utf8))) ?? []
        let names = Dictionary(((try? await entities(switchDomains)) ?? []).map { ($0.id, $0.name) }) { a, _ in a }
        return shared.compactMap { pair in
            guard let id = pair.first else { return nil }
            let name = pair.count > 1 && !pair[1].isEmpty ? pair[1] : names[id] ?? id
            return (id, name)
        }
    }

    static func isOn(_ id: String, timeout: TimeInterval = 15) async throws -> Bool {
        try JSONDecoder().decode(EntityState.self, from: try await request("/api/states/" + id, nil, timeout: timeout)).state == "on"
    }

    static func turn(_ id: String, on: Bool) async throws {
        // A shortcut can pass any entity here, not only one from the list, or several joined by commas.
        guard id.wholeMatch(of: /[a-z0-9_]+\.[a-z0-9_]+/) != nil, switchDomains.contains(domain(id)) else { return }
        _ = try await request("/api/services/homeassistant/turn_" + (on ? "on" : "off"), ["entity_id": id])
        // A light reports its new state a moment later. Asked at once, the toggle would show the old one.
        let deadline = Date.now + 3
        while Date.now < deadline {
            if (try? await isOn(id, timeout: max(deadline.timeIntervalSinceNow, 0.5))) == on { return }
            try await Task.sleep(for: .milliseconds(300))
        }
    }

    private static func entities(_ domains: Set<String>) async throws -> [(id: String, name: String)] {
        let states = try JSONDecoder().decode([EntityState].self, from: try await request("/api/states", nil))
        return states.filter { domains.contains(domain($0.entity_id)) }
            .map { ($0.entity_id, $0.attributes.friendly_name ?? $0.entity_id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func domain(_ id: String) -> String {
        String(id.prefix { $0 != "." })
    }

    struct StatusError: Error { let code: Int }

    private static func request(_ path: String, _ body: [String: Any]?, timeout: TimeInterval = 15) async throws -> Data {
        let base = secret("widgetHAURL")
        guard !base.isEmpty, let url = URL(string: base + path) else { throw NotConnected() }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.setValue("Bearer \(secret("haToken"))", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw StatusError(code: status) }
        return data
    }

    /// The app's Home Assistant address and token: the widget shares the app's keychain group.
    private static func secret(_ key: String) -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                    kSecAttrSynchronizable as String: kSecAttrSynchronizableAny, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private struct ItemsReply: Decodable {
        let service_response: [String: List]
        struct List: Decodable { let items: [Item] }
        struct Item: Decodable { let uid: String; let summary: String; let status: String }
    }

    private struct EntityState: Decodable {
        let entity_id: String
        let state: String
        let attributes: Attributes
        struct Attributes: Decodable { let friendly_name: String? }
    }
}
