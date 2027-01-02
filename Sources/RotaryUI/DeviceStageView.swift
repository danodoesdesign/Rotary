import BarKit
import BarKitDevices
import RotaryCore
import RotaryDevices
import SwiftUI

/// The chosen device in 3D on BarKit's grid: a still ghost until it is
/// connected, then the device itself, turning. It gives way when its button is
/// pressed or its handle squeezed, and a tag says so.
public struct DeviceStageView: View {
    let model: RotaryModel
    var adaptsToWidth = false
    @Environment(\.stillPressTag) private var stillPressTag

    public var body: some View {
        let device = Self.shape(of: model.device, in: model.tingColour)
        let width = MenuTheme.Metrics.width - 2 * MenuTheme.Metrics.contentInset
        let compact = (width - MenuTheme.Metrics.sectionSpacing) / 2
        let framed = adaptsToWidth
            ? device.adapting(to: device.inDevicePair.stance, over: compact...width) : device
        GridSection {
            DeviceStage(framed, isConnected: model.isConnected, press: model.press)
                // Another device starts afresh, rather than changing shape.
                .id(device.id)
        }
        .overlay(alignment: .topTrailing) {
            ZStack {
                if stillPressTag ?? (model.isPressShown ? 1 : 0) > 0 {
                    PressTag(
                        device: model.device, isLit: model.isCueShown,
                        // Without the click there is nothing to say for it.
                        isLetGo: model.tingRadioClick && model.press.count > 0 && !model.press.isHeld)
                        .opacity(stillPressTag ?? 1)
                        .transition(.opacity)
                }
            }
            .padding(8)
            .animation(.easeOut(duration: model.isPressShown ? 0.1 : 0.35), value: model.isPressShown)
        }
    }

    /// Makes ready to draw in the background, so the first menu doesn't wait for
    /// it. Called once at launch.
    public static func prepare() {
        DeviceStage.prepare()
    }

    static func shape(of device: ChosenDevice, in colour: TingColour) -> DeviceModel {
        switch (device, colour) {
        case (.popPhone, _): .popPhone
        case (.ting, .ting): .ting
        case (.ting, .fxMic): .fxMic
        }
    }
}

#Preview("Not connected") {
    DeviceStageView(model: .preview(.notConnected))
        .frame(width: 292)
        .padding()
}

#Preview("Connected") {
    DeviceStageView(model: .preview(.fxMicConnected))
        .frame(width: 292)
        .padding()
}
