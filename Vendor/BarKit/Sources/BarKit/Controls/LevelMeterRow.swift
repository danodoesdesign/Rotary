import SwiftUI

/// A live audio level as a left-to-right bar history, sitting where a slider
/// row would: an icon on the left and the bars filling the rest. Meters only
/// while on screen: `onAppear` and `onDisappear` let the host start and stop
/// its capture, so a microphone is never held open behind a closed menu.
///
/// `level` is polled at 20 Hz; each reading gets instant attack and a soft
/// `release`, and is stretched with an S-curve when `exaggerates` so a quiet
/// room reads as quiet and speech peaks fill the row. Pass `fixedSamples` to
/// draw a still history instead, for previews and screenshots.
public struct LevelMeterRow: View {
    private let level: () -> Float
    private let isLive: Bool
    private let isEnabled: Bool
    private let systemImage: String
    private let help: String?
    private let accessibilityLabel: String
    private let fixedSamples: [Float]?
    private let release: Float
    private let exaggerates: Bool
    private let onAppear: () -> Void
    private let onDisappear: () -> Void

    /// Recent levels, newest last; sized to the widest the row can be.
    @State private var samples: [Float] = []
    @State private var smoothed: Float = 0

    public init(
        level: @escaping () -> Float,
        isLive: Bool,
        isEnabled: Bool = true,
        systemImage: String = "mic.fill",
        help: String? = nil,
        accessibilityLabel: String,
        fixedSamples: [Float]? = nil,
        release: Float = MenuTheme.Meter.release,
        exaggerates: Bool = true,
        onAppear: @escaping () -> Void = {},
        onDisappear: @escaping () -> Void = {}
    ) {
        self.level = level
        self.isLive = isLive
        self.isEnabled = isEnabled
        self.systemImage = systemImage
        self.help = help
        self.accessibilityLabel = accessibilityLabel
        self.fixedSamples = fixedSamples
        self.release = release
        self.exaggerates = exaggerates
        self.onAppear = onAppear
        self.onDisappear = onDisappear
    }

    /// Stretches an honest meter reading for the display: quiet gets quieter
    /// and loud gets louder (an S-curve, then a lift so speech peaks fill the
    /// row), because a flat-ish bar is no fun to talk at. Maps 0 to 0 and 1
    /// to 1 and never decreases.
    public nonisolated static func exaggerate(_ level: Float) -> Float {
        let x = min(max(level, 0), 1)
        let s = x * x * (3 - 2 * x)
        return min(s * MenuTheme.Meter.exaggerationLift, 1)
    }

    public var body: some View {
        HStack(spacing: MenuTheme.Track.spacing) {
            if let help {
                TrackIcon(systemImage: systemImage)
                    .help(help)
            } else {
                TrackIcon(systemImage: systemImage)
            }

            bars
        }
        .opacity(isEnabled ? 1 : MenuTheme.Motion.receded)
        .animation(MenuTheme.Motion.quick, value: isEnabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(Text(verbatim: isLive ? "\(Int(smoothed * 100)) percent" : "Not listening"))
        .onAppear(perform: onAppear)
        .onDisappear {
            onDisappear()
            samples.removeAll()
            smoothed = 0
        }
    }

    private var bars: some View {
        TimelineView(.periodic(from: .now, by: MenuTheme.Meter.sampleInterval)) { context in
            LevelHistoryBars(samples: fixedSamples ?? samples, isActive: isLive || fixedSamples != nil)
                .onChange(of: context.date) { _, _ in tick() }
        }
    }

    /// Pulls the source's latest level with instant attack and a soft
    /// release, and shifts it into the history.
    private func tick() {
        let reading = level()
        let shaped = exaggerates ? Self.exaggerate(reading) : min(max(reading, 0), 1)
        smoothed = max(shaped, smoothed * release)
        samples.append(isLive ? smoothed : 0)
        if samples.count > MenuTheme.Meter.historyCapacity {
            samples.removeFirst(samples.count - MenuTheme.Meter.historyCapacity)
        }
    }
}

#Preview("Live") {
    let samples: [Float] = (0..<60).map { Float(abs(sin(Double($0) * 0.4)) * 0.8) }
    LevelMeterRow(
        level: { 0 },
        isLive: true,
        help: "Listening while the menu is open",
        accessibilityLabel: "Audio level",
        fixedSamples: samples
    )
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Not listening") {
    LevelMeterRow(level: { 0 }, isLive: false, isEnabled: false, accessibilityLabel: "Audio level")
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
