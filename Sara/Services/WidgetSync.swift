import Foundation
import WidgetKit

/// The widgets read Home Assistant themselves. The address goes to the keychain, whose group the widget shares
/// (as the token is there already), and the widget is refreshed when a list changes.
enum WidgetSync {
    static func share(url: String) {
        guard Keychain.get("widgetHAURL") != url else { return }
        // Each device has its own address.
        Keychain.set("widgetHAURL", url, synced: false)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func listsChanged() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The Control Center toggles offer what the panel shows: its lights and switches, with the panel's names.
    static func share(panel: Panel) {
        var seen = Set<String>()
        let switches = panel.blocks.flatMap(\.items)
            .filter { ["light", "switch", "fan", "input_boolean"].contains(PanelItem.domain($0.entity)) && seen.insert($0.entity).inserted }
            .map { [$0.entity, $0.name ?? ""] }
        let json = String(decoding: (try? JSONEncoder().encode(switches)) ?? Data(), as: UTF8.self)
        guard Keychain.get("widgetSwitches") != json else { return }
        Keychain.set("widgetSwitches", json, synced: false)
        ControlCenter.shared.reloadAllControls()
    }
}
