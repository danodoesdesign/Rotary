import SwiftUI

/// A row of centre-symmetric capsule bars showing recent audio levels, newest
/// on the right: the Voice Memos and Messages waveform language, drawn in the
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
    nonisolated public static func barCount(for width: CGFloat) -> Int {
        max(Int((width + MenuTheme.Meter.barGap) / (MenuTheme.Meter.barWidth + MenuTheme.Meter.barGap)), 1)
    }

    /// The same geometry for a native live meter and the SwiftUI canvas.
    nonisolated public static func bars(for samples: [Float], in size: CGSize) -> [(rect: CGRect, isSilent: Bool)] {
        let width = MenuTheme.Meter.barWidth
        let pitch = width + MenuTheme.Meter.barGap
        let count = barCount(for: size.width)
        let visible = samples.suffix(count)
        let leading = count - visible.count
        let low = MenuTheme.Meter.minHeight
        let high = min(MenuTheme.Meter.maxHeight, size.height)
        return (0..<count).map { index in
            let sample = index < leading ? 0 : visible[visible.startIndex + index - leading]
            let height = low + CGFloat(min(max(sample, 0), 1)) * (high - low)
            let rect = CGRect(x: CGFloat(index) * pitch, y: (size.height - height) / 2, width: width, height: height)
            return (rect, sample <= 0)
        }
    }

    public var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            // Every bar carrying sound is the same colour; only silence is dimmed.
            let idle: GraphicsContext.Shading = .style(
                isActive
                    ? AnyShapeStyle(tint.opacity(MenuTheme.Meter.silentBarOpacity))
                    : AnyShapeStyle(.quaternary))
            let sound: GraphicsContext.Shading = .style(tint)

            for bar in Self.bars(for: samples, in: size) {
                context.fill(Capsule().path(in: bar.rect), with: !isActive || bar.isSilent ? idle : sound)
            }
        }
        .frame(height: MenuTheme.Track.rowHeight)
        .accessibilityHidden(true)
    }
}

#Preview {
    let samples: [Float] = (0..<60).map { Float(abs(sin(Double($0) * 0.4)) * 0.8) }
    VStack(spacing: MenuTheme.Metrics.settingSpacing) {
        LevelHistoryBars(samples: samples)
        LevelHistoryBars(samples: [], isActive: false)
    }
    .frame(width: MenuTheme.Metrics.width - 2 * MenuTheme.Metrics.contentInset)
    .padding()
}
