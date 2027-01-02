import BarKit
import BarKitDevices
import RotaryDevices
import SwiftUI

/// Every wired device, unplugged and plugged in, side by side. They stand still, so
/// that this page costs what Rotary's menu does; one turns while it is pointed at.
struct EveryState: View {
    @State private var pointedAt: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wired models · disconnected and connected")
                .font(.headline)

            Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                ForEach([false, true], id: \.self) { isConnected in
                    GridRow {
                        ForEach([DeviceModel.popPhone, .ting, .fxMic], id: \.id) {
                            stage($0, isConnected: isConnected)
                        }
                    }
                }
            }
        }
    }

    private func stage(_ device: DeviceModel, isConnected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            GridSection(height: 136) {
                DeviceStage(device.inDevicePair, isConnected: isConnected)
                    .environment(\.devicesRest, pointedAt != device.id)
            }
            .onHover { isOver in
                if isOver { pointedAt = device.id } else if pointedAt == device.id { pointedAt = nil }
            }
            Text("\(device.name), \(isConnected ? "on" : "off")")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    EveryState()
        .padding()
        .frame(width: 600)
}
