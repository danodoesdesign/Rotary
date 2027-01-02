import RotaryCore
import SwiftUI

/// The three dots at the top right: which device Rotary uses.
struct DeviceMenu: View {
    let model: RotaryModel
    var width: CGFloat = 24

    /// A device to pick. The Ting comes in two colours that work the same.
    enum Choice: Hashable, CaseIterable, Identifiable {
        case popPhone, ting, fxMic

        var id: Self { self }

        var device: ChosenDevice { self == .popPhone ? .popPhone : .ting }

        var colour: TingColour? {
            switch self {
            case .popPhone: nil
            case .ting: .ting
            case .fxMic: .fxMic
            }
        }

        var name: String { colour?.name ?? device.name }
    }

    var body: some View {
        Menu {
            Picker("Device", selection: Binding(get: { model.choice }, set: { model.choose($0) })) {
                ForEach(Choice.allCases.filter { model.detects($0.device) }) { Text($0.name).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: width, height: min(24, width + 3), alignment: .trailing)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Choose the device. Plugging one in switches to it.")
        .accessibilityLabel("Device")
        .accessibilityValue(model.choice.name)
    }
}

extension RotaryModel {
    var choice: DeviceMenu.Choice {
        switch (device, tingColour) {
        case (.popPhone, _): .popPhone
        case (.ting, .ting): .ting
        case (.ting, .fxMic): .fxMic
        }
    }

    func choose(_ choice: DeviceMenu.Choice) {
        if let colour = choice.colour { setTingColour(colour) }
        setDevice(choice.device)
    }
}

#Preview {
    DeviceMenu(model: .preview(.tingConnected))
        .padding()
}
