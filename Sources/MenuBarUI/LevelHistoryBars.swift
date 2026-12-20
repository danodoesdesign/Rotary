import SwiftUI

/// A row of centre-symmetric capsule bars showing recent audio levels, newest
/// on the right — the Voice Memos / Messages waveform language, drawn in the
/// SF `waveform` bar proportions at menu scale. Fills whatever width it is
/// given; the number of bars follows from the width. Silence still draws each
/// bar as a small dot, so the row keeps its shape when nothing is happening.
///
/// Rendering is a single `Canvas` pass, so a 20 Hz refresh costs nothing.
public struct LevelHistoryBars: View {
    /// Levels 0…1, oldest first. Only the trailing `barCount` are drawn.
    let samples: [Float]
    var tint: Color
    var isActive: Bool

    public init(samples: [Float], tint: Color = .accentColor, isActive: Bool = true) {
        self.samples = samples
        self.tint = tint
        self.isActive = isActive
    }

    /// How many bars fit in a width.
    public static func barCount(for width: CGFloat) -> Int {
        max(Int((width + MenuTheme.Bar.levelBarGap) / (MenuTheme.Bar.levelBarWidth + MenuTheme.Bar.levelBarGap)), 1)
    }

    public var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            let width = MenuTheme.Bar.levelBarWidth
            let pitch = width + MenuTheme.Bar.levelBarGap
            let count = Self.barCount(for: size.width)
            let visible = samples.suffix(count)
            let leading = count - visible.count
            let minHeight = MenuTheme.Bar.levelBarMinHeight
            let maxHeight = min(MenuTheme.Bar.levelBarMaxHeight, size.height)
            // Every bar carrying sound is the same colour; only silence is dimmed.
            let idle: GraphicsContext.Shading = .style(
                isActive ? AnyShapeStyle(tint.opacity(0.28)) : AnyShapeStyle(.quaternary))
            let sound: GraphicsContext.Shading = .style(tint)

            for index in 0..<count {
                let x = CGFloat(index) * pitch
                let sample: Float =
                    index < leading ? 0 : visible[visible.index(visible.startIndex, offsetBy: index - leading)]
                let level = CGFloat(min(max(sample, 0), 1))
                let height = minHeight + level * (maxHeight - minHeight)
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: width, height: height)
                context.fill(Capsule().path(in: rect), with: !isActive || sample <= 0 ? idle : sound)
            }
        }
        .frame(height: MenuTheme.Bar.rowHeight)
        .accessibilityHidden(true)
    }
}

#Preview {
    let samples: [Float] = (0..<60).map { Float(abs(sin(Double($0) * 0.4)) * 0.8) }
    VStack(spacing: 12) {
        LevelHistoryBars(samples: samples)
        LevelHistoryBars(samples: [], isActive: false)
    }
    .frame(width: 288)
    .padding()
}
