import BarKit
import BarKitDevices
import RotaryDevices
import SwiftUI

/// Keep Bluetooth out of the menu until the watcher reports one usable remote.
struct DevicePair: View {
    let model: RotaryModel
    let remote: RemotePanel

    var body: some View {
        VStack(spacing: 0) {
            DeviceShelf(model.shelf) {
                DeviceHeading(model.deviceName, fullName: model.deviceTechnicalName, status: model.statusText) {
                    SoundButtons(model: model, diameter: model.shelf == .both ? 20 : 24)
                    if model.tingEnabled {
                        DeviceMenu(model: model, width: model.shelf == .both ? 17 : 24)
                    }
                }
                DeviceStageView(model: model, adaptsToWidth: true)
            } secondary: {
                DeviceHeading("Siri Remote", fullName: "Apple Siri Remote · A1513", status: remote.status) {
                    BluetoothButton("Show Siri Remote shortcuts", action: remote.openShortcuts)
                }
                GridSection {
                    DeviceStage(.siriRemote, isConnected: true, press: remote.press)
                }
                .overlay(alignment: .topTrailing) {
                    if let button = remote.last { DevicePressBadge(button.name) }
                }
            }
            if model.shelf == .empty {
                HStack {
                    Text(model.remoteEnabled ? "Waiting for remote" : "No hardware selected").foregroundStyle(.secondary)
                    Spacer()
                    Button("Enable wired hardware") { model.setWiredEnabled(true) }
                        .controlSize(.small)
                }
                .frame(minHeight: 34)
            }
        }
    }
}
