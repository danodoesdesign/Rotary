import MenuBarUI
import RotaryCore
import SwiftUI

/// The chosen device's live audio as a left-to-right bar history, sitting where
/// Latte's brightness slider sits: a mic on the left, a waveform mark on the
/// right, and the bars between.
///
/// The POP Phone is metered only while this view can be seen, so the mic is
/// never held open for it behind a closed menu or a window that is covered. The Ting is listened to anyway, to detect it.
struct DeviceWaveformView: View {
    let model: RotaryModel

    @State private var isLive = false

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
                .accessibilityHidden(true)

            if let samples = model.previewSamples {
                LevelHistoryBars(samples: samples)
            } else {
                LevelHistoryBars(samples: [], isActive: false)
                    .opacity(isLive ? 0 : 1)
                    .overlay { LiveBars(model: model, isLive: $isLive) }
            }
        }
        .opacity(model.isConnected ? 1 : 0.45)
        // Plugged in, or chosen, while the menu is open.
        .onChange(of: model.isConnected) { model.updateMetering() }
    }

    private var helpText: String {
        guard model.device == .popPhone else {
            return model.isConnected
                ? "What your \(model.deviceName) hears" : "Connect the \(model.deviceName) to see its audio"
        }
        return phoneHelpText
    }

    private var phoneHelpText: String {
        switch model.meterState {
        case .running: "Listening to the handset while the menu is open"
        case .starting: "Opening the handset…"
        case .stopped: model.isConnected ? "Handset audio" : "Connect the POP Phone to see its audio"
        case .unavailable(let reason): reason
        }
    }
}

#Preview("Live") {
    DeviceWaveformView(model: .preview(.connected))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Not connected") {
    DeviceWaveformView(model: .preview(.notConnected))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
