import SwiftUI

/// A small question mark that opens a popover of free-form help. Sits beside a
/// title or a row; the host supplies the popover's content and gets a
/// `dismiss` closure to wire to its own Close button.
public struct HelpButton<Content: View>: View {
    let help: String
    let accessibilityLabel: String
    var arrowEdge: Edge
    var width: CGFloat
    let content: (_ dismiss: @escaping () -> Void) -> Content

    @State private var isPresented = false

    public init(
        help: String,
        accessibilityLabel: String,
        arrowEdge: Edge = .trailing,
        width: CGFloat = MenuTheme.Metrics.popoverWidth,
        @ViewBuilder content: @escaping (_ dismiss: @escaping () -> Void) -> Content
    ) {
        self.help = help
        self.accessibilityLabel = accessibilityLabel
        self.arrowEdge = arrowEdge
        self.width = width
        self.content = content
    }

    public var body: some View {
        Button(action: { isPresented.toggle() }) {
            Image(systemName: "questionmark.circle")
                .font(MenuTheme.Typography.helpIcon)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(accessibilityLabel)
        .popover(isPresented: $isPresented, arrowEdge: arrowEdge) {
            content { isPresented = false }
                .padding(MenuTheme.Metrics.contentInset)
                .frame(width: width)
        }
    }
}

#Preview {
    HStack(spacing: MenuTheme.Metrics.headerAccessorySpacing) {
        Text(verbatim: "Example Device")
            .font(MenuTheme.Typography.title)
        HelpButton(help: "Click for details.", accessibilityLabel: "About this device") { dismiss in
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.flowSpacing) {
                Text(verbatim: "Is this right?")
                    .bold()
                Text(verbatim: "Free-form help goes here.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button(action: dismiss) { Text(verbatim: "Close") }
                }
                .controlSize(.small)
            }
        }
    }
    .padding()
}
