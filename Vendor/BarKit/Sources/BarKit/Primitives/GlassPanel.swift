import SwiftUI

/// A rounded Liquid Glass panel for option trays and flows. Every tray gets
/// the same glass and the same soft shadow, whatever its height or content.
/// Uses the macOS 26 `.glassEffect` modifier.
public struct GlassPanel<Content: View>: View {
    @ViewBuilder let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .padding(MenuTheme.Metrics.trayPadding)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: MenuTheme.Metrics.trayCornerRadius))
            .shadow(
                color: MenuTheme.Palette.trayShadow,
                radius: MenuTheme.Metrics.trayShadowRadius,
                y: MenuTheme.Metrics.trayShadowOffset
            )
    }
}

#Preview {
    GlassPanel {
        Text(verbatim: "Glass")
            .frame(width: 200)
    }
    .padding()
}
