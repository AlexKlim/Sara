import Foundation

extension NightMode {
    /// As set in the settings. The defaults match the @AppStorage ones in the views.
    @MainActor static var current: NightMode {
        let d = UserDefaults.standard
        return NightMode(enabled: d.object(forKey: "nightEnabled") as? Bool ?? PowerSaver.isWallPanel,
                         start: d.object(forKey: "nightStart") as? Int ?? 23, end: d.object(forKey: "nightEnd") as? Int ?? 10)
    }
}
