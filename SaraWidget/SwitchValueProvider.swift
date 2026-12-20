import WidgetKit

struct SwitchValueProvider: AppIntentControlValueProvider {
    func previewValue(configuration: SwitchSettings) -> SwitchState {
        SwitchState(device: configuration.device, isOn: false)
    }

    func currentValue(configuration: SwitchSettings) async throws -> SwitchState {
        guard let device = configuration.device else { return SwitchState(device: nil, isOn: false) }
        return SwitchState(device: device, isOn: try await WidgetStore.isOn(device.id))
    }
}
