import SwiftUI

/// A quiet footnote under a section, or the same line in red when it reports
/// a problem. Selectable, so a user can copy an error into a report.
public struct MenuNote: View {
    public enum Style: Sendable {
        case quiet
        case error
    }

    let text: String
    var style: Style

    public init(_ text: String, style: Style = .quiet) {
        self.text = text
        self.style = style
    }

    public var body: some View {
        Text(text)
            .font(MenuTheme.Typography.description)
            .foregroundStyle(style == .error ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(style == .error ? "Error: \(text)" : text)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
        MenuNote("Presets apply to the connected device only.")
        MenuNote("Could not reach the device. Check its cable and try again.", style: .error)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
