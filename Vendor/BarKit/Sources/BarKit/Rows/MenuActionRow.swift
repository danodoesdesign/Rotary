import SwiftUI

/// A hover-highlighted action inside a settings stack, drawn like the Refresh
/// and Quit rows in the footer: the title leading, an optional shortcut hint
/// trailing in tertiary text.
///
/// Rows in a settings stack are usually padded by `rowHorizontalPadding` so
/// their text lines up with the content inset. A `.menuRow` button adds that
/// same padding inside its highlight, so placed in such a stack its text would
/// sit one padding too far in and its highlight would stop short of the
/// footer rows' edges. `insetToMatchStack` pulls the row back out by that
/// padding so the highlight and label line up with the footer; pass `false`
/// when the row sits directly in an unpadded column of `.menuRow` buttons.
public struct MenuActionRow: View {
    let title: String
    var systemImage: String?
    var shortcutHint: String?
    var insetToMatchStack: Bool
    let action: () -> Void

    public init(
        _ title: String,
        systemImage: String? = nil,
        shortcutHint: String? = nil,
        insetToMatchStack: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.shortcutHint = shortcutHint
        self.insetToMatchStack = insetToMatchStack
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack {
                if let systemImage {
                    Label(title, systemImage: systemImage)
                } else {
                    Text(title)
                }
                Spacer()
                if let shortcutHint {
                    Text(shortcutHint)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.menuRow)
        .padding(.horizontal, insetToMatchStack ? -MenuTheme.Metrics.rowHorizontalPadding : 0)
    }
}

#Preview {
    @Previewable @State var isOn = true
    VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
        SettingRow(title: "Match brightness", description: "Follows the Mac's brightness.", isOn: $isOn)
            .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
        MenuActionRow("Calibrate…") {}
        MenuActionRow("Open log", systemImage: "doc.text", shortcutHint: "⌘L") {}
        MenuActionRow("Unpadded row", insetToMatchStack: false) {}
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
