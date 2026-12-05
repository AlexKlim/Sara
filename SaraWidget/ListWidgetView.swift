import AppIntents
import SwiftUI
import WidgetKit

/// The list's items, bought ones crossed out. A tap checks one off or back on.
struct ListWidgetView: View {
    let entry: ListEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let list = entry.list {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(verbatim: list.name).font(.headline).lineLimit(1)
                    Spacer()
                    if !entry.fresh {
                        Image(systemName: "wifi.slash").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if entry.items.isEmpty {
                    Spacer()
                    Text("Everything is bought").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: columns), alignment: .leading, spacing: 8) {
                        ForEach(sorted[page * perPage ..< min(sorted.count, (page + 1) * perPage)], id: \.uid) { item in
                            row(item, list: list.id)
                        }
                    }
                    Spacer(minLength: 0)
                    if pages > 1 {
                        HStack(spacing: 4) {
                            Spacer()
                            arrow("chevron.up", to: page - 1, list: list.id)
                            Text(verbatim: "\(page + 1)/\(pages)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            arrow("chevron.down", to: page + 1, list: list.id)
                        }
                    }
                }
            }
        } else {
            Text("Pick a list in the widget's settings").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func checked(_ item: WidgetItem) -> Bool { entry.pending[item.uid] ?? item.done }

    /// Bought ones last, also those just tapped.
    private var sorted: [WidgetItem] { entry.items.filter { !checked($0) } + entry.items.filter(checked) }

    private var perPage: Int { rows * columns }
    private var pages: Int { max(1, (entry.items.count + perPage - 1) / perPage) }
    private var page: Int { min(max(entry.page, 0), pages - 1) }

    private func arrow(_ symbol: String, to page: Int, list: String) -> some View {
        Button(intent: ShowPage(list: list, page: page)) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).frame(width: 28, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
        .disabled(page < 0 || page >= pages)
        .opacity(page < 0 || page >= pages ? 0.3 : 1)
    }

    private func row(_ item: WidgetItem, list: String) -> some View {
        let checked = checked(item)
        return Button(intent: CheckItem(list: list, uid: item.uid, done: !checked)) {
            HStack(spacing: 8) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? Color.secondary : Color.accentColor)
                Text(verbatim: item.summary)
                    .strikethrough(checked)
                    .foregroundStyle(checked ? .secondary : .primary)
                    .lineLimit(1)
            }
            .font(.subheadline)
        }
        .buttonStyle(.plain)
    }

    private var columns: Int { family == .systemMedium || family == .systemExtraLarge ? 2 : 1 }

    private var rows: Int {
        switch family {
        case .systemSmall, .systemMedium: 3
        default: 9
        }
    }
}
