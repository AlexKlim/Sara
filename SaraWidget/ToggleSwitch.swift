import AppIntents

/// A tap on the toggle: the device is turned on or off.
struct ToggleSwitch: SetValueIntent {
    static let title: LocalizedStringResource = "Turn on or off"
    @Parameter(title: "Device") var device: HomeSwitch?
    @Parameter(title: "On") var value: Bool

    init() {}

    init(device: HomeSwitch?) {
        self.device = device
    }

    func perform() async throws -> some IntentResult {
        if let device { try await WidgetStore.turn(device.id, on: value) }
        return .result()
    }
}
