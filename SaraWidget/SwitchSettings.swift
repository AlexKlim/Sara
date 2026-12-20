import AppIntents

/// The toggle's settings: which device it turns on and off.
struct SwitchSettings: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Switch"
    @Parameter(title: "Device") var device: HomeSwitch?
}
