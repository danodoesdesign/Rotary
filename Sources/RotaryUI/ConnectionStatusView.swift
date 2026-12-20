import MenuBarUI
import SwiftUI

/// The POP Phone's name and connection state at the top of the menu, built
/// exactly like Latte's `DisplayStatusView`: the name in bold as a plain button
/// — clicking it reveals the handset's full product name until the pointer
/// leaves — with a quiet, selectable status line beneath it. The text carries
/// the state; there is no status dot and no icon.
struct ConnectionStatusView: View {
    let model: RotaryModel

    @State private var showsTechnicalName = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Button(action: toggleName) {
                    Text(showsTechnicalName ? model.deviceTechnicalName : model.deviceName)
                        .bold()
                }
                .buttonStyle(.plain)
                .help("Click to show the handset's full name")
                .accessibilityLabel(showsTechnicalName ? model.deviceTechnicalName : model.deviceName)
                .accessibilityHint("Shows the handset's full name")
                .onHover { isHovering in
                    if !isHovering {
                        showsTechnicalName = false
                    }
                }

                Text(model.statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onDisappear { showsTechnicalName = false }

            Spacer(minLength: 8)
        }
        // Title plus one status line, so the row height never jumps.
        .frame(minHeight: 34, alignment: .top)
    }

    private func toggleName() {
        showsTechnicalName.toggle()
    }
}

#Preview("Not connected") {
    ConnectionStatusView(model: .preview(connected: false))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Connected") {
    ConnectionStatusView(model: .preview(connected: true))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
