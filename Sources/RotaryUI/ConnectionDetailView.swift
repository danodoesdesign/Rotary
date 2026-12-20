import MenuBarUI
import RotaryCore
import SwiftUI

/// What a connection does, shown in the tray under its row: a three-step
/// hand-off graphic (your mic → the handset → your mic), a short explanation
/// of when the handset is — and isn't — the microphone, and the shortcut the
/// button sends to the app.
struct ConnectionDetailView: View {
    let model: RotaryModel
    let connection: HandsetConnection

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HandoffGraphic(isActive: model.activeConnection == connection && model.micSwapStatus == .active)

            VStack(alignment: .leading, spacing: 6) {
                Text(primaryText)
                Text(secondaryText)
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)

            ShortcutRecorderField(
                title: "Shortcut",
                shortcut: model.shortcut(for: connection),
                onChange: { model.setShortcut($0, for: connection) }
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var primaryText: String {
        switch connection {
        case .wisprFlow:
            "Press the handset button to start a Wispr Flow dictation. While the handset is recording it becomes your Mac's microphone; the moment it stops, your previous mic comes back."
        }
    }

    private var secondaryText: String {
        switch connection {
        case .wisprFlow:
            "Nothing else changes — dictations you start from the keyboard or mouse keep using your usual mic."
        }
    }
}

/// The mic's journey as three glyphs joined by arrows: your usual mic, the
/// handset taking over (highlighted), then your usual mic back again — off,
/// on, off. The outer steps dim while the handset really is the live mic.
private struct HandoffGraphic: View {
    let isActive: Bool

    var body: some View {
        HStack(spacing: 10) {
            step("mic.fill", label: "Your mic", dimmed: isActive)
            arrow
            step("phone.fill", label: "Handset", highlighted: true)
            arrow
            step("mic.fill", label: "Your mic", dimmed: isActive)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your mic hands over to the handset while it records, then takes back over")
    }

    private var arrow: some View {
        Image(systemName: "arrow.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tertiary)
    }

    private func step(_ symbol: String, label: String, highlighted: Bool = false, dimmed: Bool = false) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: MenuTheme.Metrics.iconChoiceSize, height: MenuTheme.Metrics.iconChoiceSize)
                .background(
                    Circle().fill(highlighted ? AnyShapeStyle(.tint) : AnyShapeStyle(MenuTheme.Palette.label(0.1)))
                )
                .foregroundStyle(highlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .opacity(dimmed ? 0.4 : 1)
        .animation(MenuTheme.Motion.quick, value: dimmed)
    }
}

#Preview {
    GlassPanel {
        ConnectionDetailView(model: .preview(.connectionsExpanded), connection: .wisprFlow)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
