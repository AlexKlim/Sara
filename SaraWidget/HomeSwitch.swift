import AppIntents

/// A Home Assistant switch or light to pick for a Control Center toggle.
struct HomeSwitch: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Device"
    static let defaultQuery = HomeSwitchQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    func symbol(on: Bool) -> String { id.hasPrefix("light.") ? (on ? "lightbulb.fill" : "lightbulb") : "power" }
}
