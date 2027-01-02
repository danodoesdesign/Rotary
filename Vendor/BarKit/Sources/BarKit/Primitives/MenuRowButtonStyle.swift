import SwiftUI

/// A full-width, hover-highlighted row like the action rows at the bottom of
/// the system Wi-Fi and Bluetooth menus.
public struct MenuRowButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        MenuRowButtonBody(configuration: configuration)
    }
}

extension ButtonStyle where Self == MenuRowButtonStyle {
    public static var menuRow: MenuRowButtonStyle { MenuRowButtonStyle() }
}

private struct MenuRowButtonBody: View {
    let configuration: ButtonStyle.Configuration

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
            .padding(.vertical, MenuTheme.Metrics.rowVerticalPadding)
            .background {
                RoundedRectangle(cornerRadius: MenuTheme.Metrics.rowCornerRadius)
                    .fill(configuration.isPressed ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.quaternary))
                    .opacity(isHovering && isEnabled ? 1 : 0)
            }
            .contentShape(RoundedRectangle(cornerRadius: MenuTheme.Metrics.rowCornerRadius))
            .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .onHover { isHovering = $0 }
    }
}

#Preview {
    VStack(spacing: 0) {
        Button(action: {}) { Text(verbatim: "Refresh") }
        Button(action: {}) { Text(verbatim: "Quit Example") }
    }
    .buttonStyle(.menuRow)
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
