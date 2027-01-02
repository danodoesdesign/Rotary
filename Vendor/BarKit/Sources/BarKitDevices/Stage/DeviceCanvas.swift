import SwiftUI

/// The live stage, as a SwiftUI view.
struct DeviceCanvas: NSViewRepresentable {
    let model: DeviceModel
    let isConnected: Bool
    let press: DevicePress
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.devicesRest) private var rests

    func makeNSView(context: Context) -> DeviceView {
        DeviceView(model, isConnected: isConnected, press: press, reducesMotion: reducesMotion)
    }

    func updateNSView(_ view: DeviceView, context: Context) {
        view.show(
            model, isConnected: isConnected, press: press, reducesMotion: reducesMotion, isDark: colorScheme == .dark,
            rests: rests)
    }
}

extension EnvironmentValues {
    /// Whether a connected device stands still once it has arrived, rather
    /// than turning for as long as it is seen. It still gives way to a press.
    /// For pages with several devices, which would all keep drawing.
    @Entry public var devicesRest = false
}
