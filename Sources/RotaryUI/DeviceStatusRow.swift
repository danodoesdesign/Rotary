import MenuBarUI
import SwiftUI

/// A device's name and connection state, built exactly like Latte's
/// `DisplayStatusView`: the name in bold as a plain button — clicking it
/// reveals the device's full product name until the pointer leaves — with a
/// quiet, selectable status line beneath it. The text carries the state; there
/// is no status dot and no icon.
struct DeviceStatusRow<Controls: View>: View {
    let name: String
    let technicalName: String
    let status: String
    /// What sits at the right.
    @ViewBuilder let controls: Controls

    @State private var showsTechnicalName = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Button(action: toggleName) {
                    Text(showsTechnicalName ? technicalName : name)
                        .bold()
                }
                .buttonStyle(.plain)
                .help("Click to show the full name")
                .accessibilityLabel(showsTechnicalName ? technicalName : name)
                .accessibilityHint("Shows the full name")
                .onHover { isHovering in
                    if !isHovering {
                        showsTechnicalName = false
                    }
                }

                Text(status)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onDisappear { showsTechnicalName = false }

            Spacer(minLength: 0)

            controls
        }
        // Title plus one status line, so the row height never jumps.
        .frame(minHeight: 34, alignment: .top)
    }

    private func toggleName() {
        showsTechnicalName.toggle()
    }
}
