import Foundation

/// An item of a Home Assistant to-do list, as the widget keeps it.
struct WidgetItem: Codable, Hashable {
    let uid: String
    let summary: String
    let done: Bool
}
