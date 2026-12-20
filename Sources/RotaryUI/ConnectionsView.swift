import MenuBarUI
import RotaryCore
import SwiftUI

/// The body of the "Connections" accordion: the apps the handset button can
/// drive, each a switch with a status line and a "how it works" tray. The
/// switches are mutually exclusive — turning one on turns the other off.
struct ConnectionsView: View {
    let model: RotaryModel
    /// Which connection's tray starts open (previews and the render tool).
    var detailInitiallyExpanded: HandsetConnection?

    private var rowInset: CGFloat { MenuTheme.Metrics.rowHorizontalPadding }

    var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
            ForEach(HandsetConnection.allCases) { connection in
                ExpandableSettingRow(
                    title: connection.title,
                    description: model.connectionStatusText(connection),
                    helpText: "Show how the \(connection.title) connection works",
                    isOn: isEnabled(connection),
                    initiallyExpanded: detailInitiallyExpanded == connection
                ) {
                    ConnectionDetailView(model: model, connection: connection)
                }
                .disabled(!model.isConnectionInstalled(connection))
            }

            if let error = model.buttonRuleError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(.horizontal, rowInset)
        .animation(MenuTheme.Motion.quick, value: model.activeConnection)
    }

    private func isEnabled(_ connection: HandsetConnection) -> Binding<Bool> {
        Binding(
            get: { model.isConnectionEnabled(connection) },
            set: { model.setConnection(connection, enabled: $0) }
        )
    }
}

#Preview {
    ConnectionsView(model: .preview(.connectionsExpanded))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
