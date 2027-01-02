import SwiftUI

/// Evenly spaced dots, drawn from the top leading corner. The texture behind
/// anything a menu lets hover or be dragged. Decorative: it takes no clicks
/// and VoiceOver skips it.
public struct DotGrid: View {
    private let spacing: CGFloat
    private let dotSize: CGFloat

    public init(spacing: CGFloat = MenuTheme.Grid.spacing, dotSize: CGFloat = MenuTheme.Grid.dotSize) {
        self.spacing = spacing
        self.dotSize = dotSize
    }

    public var body: some View {
        Canvas { context, size in
            guard spacing > 0 else { return }
            var dots = Path()
            for x in stride(from: spacing / 2, to: size.width, by: spacing) {
                for y in stride(from: spacing / 2, to: size.height, by: spacing) {
                    dots.addEllipse(
                        in: CGRect(x: x - dotSize / 2, y: y - dotSize / 2, width: dotSize, height: dotSize))
                }
            }
            context.fill(dots, with: .color(MenuTheme.Palette.gridDot))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview("Dot grid") {
    DotGrid()
        .frame(width: MenuTheme.Metrics.width, height: MenuTheme.Grid.sectionHeight)
}
