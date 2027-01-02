import struct BarKit.SettingsStack
import MenuBarUI
import SwiftUI

/// Wired behaviour belongs with the selected hardware. The menu bar and
/// startup settings apply across devices. Preview has no real login item.
struct RotarySettingsView: View {
    let model: RotaryModel

    var body: some View {
        SettingsStack {
            if model.remote != nil {
                VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
                    Text("Detect hardware").font(.headline).accessibilityAddTraits(.isHeader)
                    Toggle("POP Phone", isOn: Binding(
                        get: { model.phoneEnabled }, set: { model.setDetection(.popPhone, enabled: $0) }))
                    Toggle("Ting FX / FX-MIC", isOn: Binding(
                        get: { model.tingEnabled }, set: { model.setDetection(.ting, enabled: $0) }))
                    Toggle("Siri Remote (A1513)", isOn: Binding(
                        get: { model.remoteEnabled }, set: model.setRemoteEnabled))
                }
                .toggleStyle(.checkbox)
            }
            if model.wiredEnabled {
                VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
                    Text(model.deviceName).font(.headline).accessibilityAddTraits(.isHeader)
                    takesSound
                    if model.device == .ting { click }
                    SettingRow(
                        title: "Show waveform",
                        description: model.device == .popPhone
                            ? "Listens to the handset while the menu is open." : "Shows the Ting’s input level.",
                        isOn: showWaveform)
                }
            }
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
                MenuBarIconPicker(
                    presets: RotaryModel.presetMenuBarSymbols,
                    current: model.menuBarSymbol,
                    apply: { model.setMenuBarSymbol(from: $0) }
                )
                SettingRow(
                    title: "Hide when disconnected",
                    description: "Reopen the app to bring back the menu.",
                    isOn: showOnlyWhileConnected)
                if model.supportsLaunchAtLogin {
                    SettingRow(title: "Launch at login", isOn: launchAtLogin)
                }
            }
        }
    }

    private var click: some View {
        SettingRow(
            title: "Wait for the release click",
            description: model.tingListensForClick
                ? "Pauses won’t end a squeeze. If the click is missed, squeeze again or wait 10 seconds."
                : "A 1.5-second pause ends a squeeze.",
            isOn: Binding(get: { model.tingListensForClick }, set: { model.setTingListensForClick($0) }))
    }

    /// Off until it is turned on, for each device by itself.
    @ViewBuilder private var takesSound: some View {
        switch model.device {
        case .popPhone:
            SettingRow(
                title: "Use for input and output",
                description: "Restores your previous devices when you disconnect.",
                isOn: Binding(get: { model.popPhoneTakesSound }, set: { model.setPopPhoneTakesSound($0) }))
        case .ting:
            SettingRow(
                title: "Use as mic while squeezed",
                description: model.hasShortcut
                    ? "Your shortcut switches back to your previous microphone when you finish."
                    : "Let go to switch back to your previous microphone.",
                isOn: Binding(get: { model.hasShortcut || model.tingTakesInput }, set: { model.setTingTakesInput($0) }))
            .disabled(model.hasShortcut)
            SettingRow(
                title: "Radio click",
                description: "Plays a click when you squeeze and release.",
                isOn: Binding(get: { model.tingRadioClick }, set: { model.setTingRadioClick($0) }))
            if model.tingRadioClick { RadioSoundPicker(model: model) }
        }
    }

    private var showWaveform: Binding<Bool> {
        Binding(
            get: { model.showWaveform },
            set: { model.setShowWaveform($0) }
        )
    }

    private var launchAtLogin: Binding<Bool> {
        Binding(
            get: { model.launchAtLoginEnabled },
            set: { model.setLaunchAtLoginEnabled($0) }
        )
    }

    private var showOnlyWhileConnected: Binding<Bool> {
        Binding(
            get: { model.showOnlyWhileConnected },
            set: { model.setShowOnlyWhileConnected($0) }
        )
    }
}

#Preview {
    ScrollView {
        RotarySettingsView(model: .preview(.settingsExpanded))
            .frame(width: MenuTheme.Metrics.width)
            .padding(.vertical)
    }
}
