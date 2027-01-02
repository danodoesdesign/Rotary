import RotaryCore
import SwiftUI

/// The last ten seconds heard on the adapter, from right to left.
struct LevelTrace: View {
    /// A level every ten milliseconds, in dBFS.
    let levels: [Float]

    /// Levels sharing one bar.
    private static let share = 10
    private static let range: ClosedRange<Float> = -96 ... -16

    var body: some View {
        Canvas { context, size in
            let bars = stride(from: 0, to: levels.count, by: Self.share).map { start in
                levels[start..<min(start + Self.share, levels.count)].max() ?? Self.range.lowerBound
            }
            let room = 10 * SoundLevels.stepsPerSecond / Self.share
            let step = size.width / CGFloat(room)
            for (index, level) in bars.enumerated() {
                let height = max(size.height * Self.share(of: level), 2)
                let x = size.width - CGFloat(bars.count - index) * step
                let bar = CGRect(x: x, y: (size.height - height) / 2, width: max(step - 2, 1), height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: step / 2), with: .color(.accentColor))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 20)
        .accessibilityElement()
        .accessibilityLabel("Sound on the adapter")
        .accessibilityValue(levels.last.map { "\(Int($0.rounded())) decibels" } ?? "Nothing yet")
    }

    private static func share(of level: Float) -> CGFloat {
        CGFloat((min(max(level, range.lowerBound), range.upperBound) - range.lowerBound))
            / CGFloat(range.upperBound - range.lowerBound)
    }
}
