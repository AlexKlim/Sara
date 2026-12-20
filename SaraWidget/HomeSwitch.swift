import AppIntents

/// A Home Assistant switch or light to pick for a Control Center toggle.
struct HomeSwitch: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Device"
    static let defaultQuery = HomeSwitchQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    var symbol: String { id.hasPrefix("light.") ? "lightbulb.fill" : "power" }
}
