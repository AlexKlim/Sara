import SwiftUI
import WidgetKit

/// A Home Assistant switch or light in the Control Center, on the Lock Screen or on the Action button.
struct SwitchControl: ControlWidget {
    static let kind = "switch"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: Self.kind, provider: SwitchValueProvider()) { state in
            ControlWidgetToggle(state.device?.name ?? String(localized: "Switch"), isOn: state.isOn,
                                action: ToggleSwitch(device: state.device)) { isOn in
                Label(isOn ? String(localized: "On") : String(localized: "Off"), systemImage: state.device?.symbol(on: isOn) ?? "power")
            }
        }
        .displayName("Switch")
        .description("A Home Assistant light or switch.")
        .promptsForUserConfiguration()
    }
}
