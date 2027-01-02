import SwiftUI

/// The grid pattern as a menu section: a dotted, rounded well with content on
/// top, clipped to its corners. Use it as a `MenuPanel` hero or section for
/// anything that is placed rather than listed, such as a display arrangement
/// or a device from `BarKitDevices`.
public struct GridSection<Content: View>: View {
    private let height: CGFloat
    private let content: Content

    /// - Parameter height: The section's height. Its width is whatever the
    ///   menu gives it.
    public init(height: CGFloat = MenuTheme.Grid.sectionHeight, @ViewBuilder content: () -> Content) {
        self.height = height
        self.content = content()
    }

    public var body: some View {
        ZStack {
            MenuTheme.Palette.gridWell
            DotGrid()
            content
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(.rect(cornerRadius: MenuTheme.Grid.cornerRadius))
    }
}

#Preview("Empty") {
    GridSection {
        EmptyView()
    }
    .padding(MenuTheme.Metrics.contentInset)
    .frame(width: MenuTheme.Metrics.width)
}

#Preview("With something on it") {
    GridSection(height: 120) {
        Image(systemName: "display")
            .font(.largeTitle)
    }
    .padding(MenuTheme.Metrics.contentInset)
    .frame(width: MenuTheme.Metrics.width)
}
