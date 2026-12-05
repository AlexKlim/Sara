import Foundation
import WidgetKit

/// The list widget reads Home Assistant itself. The address goes to the keychain, whose group the widget shares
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
}
