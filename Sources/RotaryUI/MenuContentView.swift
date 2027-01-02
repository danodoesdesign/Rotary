import struct BarKit.DeviceShortcutPicker
import MenuBarUI
import SwiftUI

/// The menu's root view. Composes the chosen device's status row, the device
/// in 3D and its waveform, the "Shortcuts" and "Settings" accordions, and the
/// shared footer at a fixed 320-pt width, mirroring Latte's `MenuContentView`.
public struct MenuContentView: View {
    @Bindable var model: RotaryModel
    var appName = RotaryAppIdentity.name
    @State private var localShortcuts: Bool
    @State private var settingsExpanded: Bool
    private let useRemoteExpansion: Bool

    public init(
        model: RotaryModel,
        appName: String = RotaryAppIdentity.name,
        shortcutsInitiallyExpanded: Bool = false,
        settingsInitiallyExpanded: Bool = false
    ) {
        self.model = model
        self.appName = appName
        _localShortcuts = State(initialValue: shortcutsInitiallyExpanded)
        _settingsExpanded = State(initialValue: settingsInitiallyExpanded)
        useRemoteExpansion = !shortcutsInitiallyExpanded
    }

    private var shortcutExpansion: Binding<Bool> {
        guard let remote = model.remote, useRemoteExpansion else { return $localShortcuts }
        return Binding(get: { remote.shortcutsExpanded }, set: { remote.shortcutsExpanded = $0 })
    }

    // The accordion animates its height, while the menu window follows the
    // measured content a layout pass later. Commit each disclosure in one
    // transaction so the status item never follows intermediate heights.
    static func disclosure(_ value: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue }, set: { expanded in
            var update = Transaction(animation: nil)
            update.disablesAnimations = true
            update.scrollContentOffsetAdjustmentBehavior = .disabled
            withTransaction(update) { value.transaction(update).wrappedValue = expanded }
        })
    }

    @ViewBuilder private var shortcutEditor: some View {
        if let remote = model.remote {
            @Bindable var remote = remote
            if model.shelf == .both {
                DeviceShortcutPicker(
                    primary: model.deviceName, secondary: "Siri Remote", editingSecondary: $remote.configuringRemote
                )
                .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
            }
            if model.editingRemote {
                RemoteShortcuts(model: model, remote: remote)
            } else if model.wiredEnabled {
                ShortcutsView(model: model).id(model.device)
            }
        } else {
            ShortcutsView(model: model).id(model.device)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
            if let remote = model.remote {
                DevicePair(model: model, remote: remote)
                    .padding(.horizontal, MenuTheme.Metrics.contentInset)
            } else {
                DeviceStatusRow(
                    name: model.deviceName, technicalName: model.deviceTechnicalName, status: model.statusText
                ) {
                    HStack(spacing: 6) {
                        SoundButtons(model: model)
                        DeviceMenu(model: model)
                    }
                }
                .padding(.horizontal, MenuTheme.Metrics.contentInset)

                DeviceStageView(model: model)
                    .padding(.horizontal, MenuTheme.Metrics.contentInset)
            }

            if model.wiredEnabled && model.showWaveform {
                DeviceWaveformView(model: model)
                    .padding(.horizontal, MenuTheme.Metrics.contentInset)
            }

            if model.shelf != .empty {
                MenuDivider()
                SettingsDisclosureView(
                    title: "Shortcuts", detail: model.shortcutSummary,
                    expansion: Self.disclosure(shortcutExpansion)
                ) {
                    shortcutEditor
                }
                .padding(.horizontal, MenuTheme.Metrics.rowInset)
            }

            MenuDivider()

            SettingsDisclosureView(expansion: Self.disclosure($settingsExpanded)) {
                RotarySettingsView(model: model)
            }
            .padding(.horizontal, MenuTheme.Metrics.rowInset)

            MenuDivider()

            MenuFooterView(
                appName: appName,
                onRefresh: { model.refresh() },
                onQuit: { model.quit() }
            )
            .padding(.horizontal, MenuTheme.Metrics.rowInset)
        }
        .padding(.vertical, MenuTheme.Metrics.verticalInset)
        .frame(width: MenuTheme.Metrics.width)
        .task {
            // macOS doesn't say when it has been allowed.
            while !Task.isCancelled {
                model.checkPermission()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

#Preview("Not connected") {
    MenuContentView(model: .preview(.notConnected))
}

#Preview("Connected") {
    MenuContentView(model: .preview(.connected))
}

#Preview("Ting connected") {
    MenuContentView(model: .preview(.tingConnected))
}

#Preview("Shortcuts") {
    MenuContentView(model: .preview(.tingShortcuts), shortcutsInitiallyExpanded: true)
}

#Preview("Settings") {
    MenuContentView(model: .preview(.settingsExpanded), settingsInitiallyExpanded: true)
}
