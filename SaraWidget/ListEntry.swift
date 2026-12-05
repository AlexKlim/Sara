import WidgetKit

struct ListEntry: TimelineEntry {
    let date: Date
    /// Nil until a list is picked in the widget's settings.
    let list: TodoList?
    let items: [WidgetItem]
    /// Checked or unchecked here, not yet sent to Home Assistant: bought or not.
    let pending: [String: Bool]
    let page: Int
    /// False when Home Assistant was out of reach and the items are the last ones the widget got.
    let fresh: Bool
}
