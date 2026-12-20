import MenuBarUI
import SwiftUI

/// The body of the bottom "Settings" accordion: the menu-bar icon picker, then
/// the launch-at-login and visibility switches. (Connections — and each app's
/// shortcut — have their own accordion above; see `ConnectionsView`.) Mirrors
/// the layout of Latte's `SettingsDisclosureView` contents, wired to `RotaryModel`.
struct RotarySettingsView: View {
    let model: RotaryModel

    private var rowInset: CGFloat { MenuTheme.Metrics.rowHorizontalPadding }

    var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
            MenuBarIconPicker(
                presets: RotaryModel.presetMenuBarSymbols,
                current: model.menuBarSymbol,
                apply: { model.setMenuBarSymbol(from: $0) }
            )
            .padding(.horizontal, rowInset)

            Divider()
                .padding(.horizontal, rowInset)

            VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
                SettingRow(title: "Launch at login", isOn: launchAtLogin)

                SettingRow(
                    title: "Show only while device is connected",
                    description: "Open Rotary again to bring it back.",
                    isOn: showOnlyWhileConnected)

                SettingRow(
                    title: "Show handset waveform",
                    description: "Listens to the handset while this menu is open.",
                    isOn: showWaveform)
            }
            .padding(.horizontal, rowInset)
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
