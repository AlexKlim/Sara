import SwiftUI
import WidgetKit

/// A Home Assistant to-do list on the Home Screen, e.g. the shopping list, with items to check off.
@main
struct ListWidget: Widget {
    static let kind = "list"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: ListSettings.self, provider: ListProvider()) { entry in
            ListWidgetView(entry: entry).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("List")
        .description("A Home Assistant list. Tap an item when it is bought.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}
