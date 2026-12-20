import MenuBarUI
import RotaryCore
import SwiftUI

/// The handset's live audio as a left-to-right bar history, sitting where
/// Latte's brightness slider sits: a mic on the left, a waveform mark on the
/// right, and the bars between. Meters only while this view is on screen —
/// appearing starts the handset capture, disappearing stops it — so the mic
/// is never held open behind a closed menu.
struct HandsetWaveformView: View {
    let model: RotaryModel

    /// Recent levels, newest last; sized to the widest the row can be.
    @State private var samples: [Float] = []
    @State private var smoothed: Float = 0

    private static let sampleInterval: TimeInterval = 0.05
    /// Bars we keep: enough for the track plus slack for wider layouts.
    private static let capacity = 80
    /// Release per tick once the level drops, ≈250 ms to fade a peak.
    private static let release: Float = 0.85

    /// Stretches the honest meter reading for the display: quiet gets quieter
    /// and loud gets louder (an S-curve, then a lift so speech peaks fill the
    /// row), because a flat-ish bar is no fun to talk at.
    static func exaggerate(_ level: Float) -> Float {
        let x = min(max(level, 0), 1)
        let s = x * x * (3 - 2 * x)
        return min(s * 1.3, 1)
    }

    var body: some View {
        HStack(spacing: MenuTheme.Bar.spacing) {
            BarIcon(systemImage: "mic.fill")
                .help(helpText)

            bars
        }
        .opacity(model.isConnected ? 1 : 0.45)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Handset audio level")
        .accessibilityValue(isLive ? "\(Int(smoothed * 100)) percent" : "Not listening")
        .onAppear(perform: model.startMetering)
        .onDisappear {
            model.stopMetering()
            samples.removeAll()
            smoothed = 0
        }
    }

    private var bars: some View {
        TimelineView(.periodic(from: .now, by: Self.sampleInterval)) { context in
            LevelHistoryBars(samples: model.previewSamples ?? samples, isActive: isLive || model.previewSamples != nil)
                .onChange(of: context.date) { _, _ in tick() }
        }
    }

    private var isLive: Bool {
        if case .running = model.meterState { return true }
        return false
    }

    private var helpText: String {
        switch model.meterState {
        case .running: "Listening to the handset while the menu is open"
        case .starting: "Opening the handset…"
        case .stopped: model.isConnected ? "Handset audio" : "Connect the POP Phone to see its audio"
        case .unavailable(let reason): reason
        }
    }

    /// Pulls the meter's latest level with instant attack and a soft release,
    /// and shifts it into the history.
    private func tick() {
        let level = Self.exaggerate(model.handsetLevel)
        smoothed = max(level, smoothed * Self.release)
        samples.append(isLive ? smoothed : 0)
        if samples.count > Self.capacity {
            samples.removeFirst(samples.count - Self.capacity)
        }
    }
}

#Preview("Live") {
    HandsetWaveformView(model: .preview(.connected))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Not connected") {
    HandsetWaveformView(model: .preview(.notConnected))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
