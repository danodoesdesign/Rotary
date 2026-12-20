import MenuBarUI
import SwiftUI

/// The menu's root view. Composes the POP Phone status row, the "Connections"
/// and "Settings" accordions, and the shared footer at a fixed 320-pt width,
/// mirroring Latte's `MenuContentView`.
public struct MenuContentView: View {
    @Bindable var model: RotaryModel
    var connectionsInitiallyExpanded = false
    var connectionDetailInitiallyExpanded = false
    var settingsInitiallyExpanded = false

    public init(
        model: RotaryModel,
        connectionsInitiallyExpanded: Bool = false,
        connectionDetailInitiallyExpanded: Bool = false,
        settingsInitiallyExpanded: Bool = false
    ) {
        self.model = model
        self.connectionsInitiallyExpanded = connectionsInitiallyExpanded
        self.connectionDetailInitiallyExpanded = connectionDetailInitiallyExpanded
        self.settingsInitiallyExpanded = settingsInitiallyExpanded
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
            ConnectionStatusView(model: model)
                .padding(.horizontal, MenuTheme.Metrics.contentInset)

            if model.showWaveform {
                HandsetWaveformView(model: model)
                    .padding(.horizontal, MenuTheme.Metrics.contentInset)
            }

            MenuDivider()

            SettingsDisclosureView(title: "Connections", initiallyExpanded: connectionsInitiallyExpanded) {
                ConnectionsView(
                    model: model, detailInitiallyExpanded: connectionDetailInitiallyExpanded ? .wisprFlow : nil)
            }
            .padding(.horizontal, MenuTheme.Metrics.rowInset)

            MenuDivider()

            SettingsDisclosureView(initiallyExpanded: settingsInitiallyExpanded) {
                RotarySettingsView(model: model)
            }
            .padding(.horizontal, MenuTheme.Metrics.rowInset)

            MenuDivider()

            MenuFooterView(
                appName: RotaryAppIdentity.name,
                onRefresh: { model.refresh() },
                onQuit: { model.quit() }
            )
            .padding(.horizontal, MenuTheme.Metrics.rowInset)
        }
        .padding(.vertical, MenuTheme.Metrics.verticalInset)
        .frame(width: MenuTheme.Metrics.width)
    }
}

#Preview("Not connected") {
    MenuContentView(model: .preview(.notConnected))
}

#Preview("Connected") {
    MenuContentView(model: .preview(.connected))
}

#Preview("Connections") {
    MenuContentView(model: .preview(.connectionsExpanded), connectionsInitiallyExpanded: true)
}

#Preview("Settings") {
    MenuContentView(model: .preview(.settingsExpanded), settingsInitiallyExpanded: true)
}
