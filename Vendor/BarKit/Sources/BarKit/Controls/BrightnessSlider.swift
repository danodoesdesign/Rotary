import SwiftUI

/// A slider as the system Display menu draws it: a small sun on the left, a
/// large sun on the right, no label or percentage. The suns are buttons that
/// step the value, and right-clicking either offers the presets.
///
/// The host owns the value and the device: `onStep` receives -1 or +1,
/// `onCommit` fires when the knob is released, and `onPreset` receives the
/// chosen fraction of the range. With `isEnabled` false the row stays but
/// recedes, so the menu keeps its shape when the device is absent.
public struct BrightnessSlider: View {
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let isEnabled: Bool
    private let minSystemImage: String
    private let maxSystemImage: String
    private let accessibilityLabel: String
    private let stepHelp: String?
    private let presets: [BrightnessPreset]
    private let onStep: (_ direction: Double) -> Void
    private let onCommit: () -> Void
    private let onPreset: (_ fraction: Double) -> Void

    /// - Parameters:
    ///   - presets: The right-click menu; pass `[]` to have no context menu.
    ///   - onStep: Called with -1 or +1 when a sun is clicked.
    ///   - onCommit: Called when slider editing ends.
    ///   - onPreset: Called with the preset's fraction of the range.
    public init(
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        isEnabled: Bool = true,
        minSystemImage: String = "sun.min",
        maxSystemImage: String = "sun.max",
        accessibilityLabel: String = "Brightness",
        stepHelp: String? = nil,
        presets: [BrightnessPreset] = BrightnessPreset.allCases,
        onStep: @escaping (_ direction: Double) -> Void,
        onCommit: @escaping () -> Void,
        onPreset: @escaping (_ fraction: Double) -> Void = { _ in }
    ) {
        _value = value
        self.range = range
        self.isEnabled = isEnabled
        self.minSystemImage = minSystemImage
        self.maxSystemImage = maxSystemImage
        self.accessibilityLabel = accessibilityLabel
        self.stepHelp = stepHelp
        self.presets = presets
        self.onStep = onStep
        self.onCommit = onCommit
        self.onPreset = onPreset
    }

    public var body: some View {
        HStack(spacing: MenuTheme.Track.spacing) {
            stepButton(systemImage: minSystemImage, direction: -1, accessibilityLabel: "Decrease \(lowercasedLabel)")

            Slider(value: $value, in: range, onEditingChanged: editingChanged)
                .controlSize(.large)
                .frame(height: MenuTheme.Track.rowHeight)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))

            stepButton(systemImage: maxSystemImage, direction: 1, accessibilityLabel: "Increase \(lowercasedLabel)")
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : MenuTheme.Motion.receded)
        .animation(MenuTheme.Motion.quick, value: isEnabled)
    }

    private func stepButton(systemImage: String, direction: Double, accessibilityLabel: String) -> some View {
        let button = TrackIconButton(systemImage: systemImage) { onStep(direction) }
            .accessibilityLabel(accessibilityLabel)
        return Group {
            if let stepHelp {
                button.help(stepHelp)
            } else {
                button
            }
        }
        .modifier(PresetMenu(presets: presets, fraction: fraction, onPreset: onPreset))
    }

    private var lowercasedLabel: String {
        accessibilityLabel.lowercased()
    }

    /// The value as a fraction of the range, for the accessibility value and
    /// the preset checkmarks.
    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return (value - range.lowerBound) / span
    }

    private func editingChanged(_ isEditing: Bool) {
        guard !isEditing else { return }
        onCommit()
    }
}

/// The right-click presets, checked when the value is within a step of one.
/// Choosing any item, checked or not, applies it. Adds nothing when the
/// preset list is empty.
private struct PresetMenu: ViewModifier {
    let presets: [BrightnessPreset]
    let fraction: Double
    let onPreset: (Double) -> Void

    func body(content: Content) -> some View {
        if presets.isEmpty {
            content
        } else {
            content.contextMenu {
                ForEach(presets) { preset in
                    Toggle(isOn: isAtPreset(preset)) {
                        Label(preset.title, systemImage: preset.systemImage)
                    }
                }
            }
        }
    }

    private func isAtPreset(_ preset: BrightnessPreset) -> Binding<Bool> {
        Binding(
            get: { preset.matches(fraction: fraction) },
            set: { _ in onPreset(preset.fraction) }
        )
    }
}

#Preview("Enabled") {
    @Previewable @State var value = 60.0
    BrightnessSlider(
        value: $value,
        in: 0...100,
        stepHelp: "Step by 10%. Right-click for presets.",
        onStep: { value = min(max(value + $0 * 10, 0), 100) },
        onCommit: {},
        onPreset: { value = $0 * 100 }
    )
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Receded") {
    @Previewable @State var value = 60.0
    BrightnessSlider(value: $value, in: 0...100, isEnabled: false, onStep: { _ in }, onCommit: {})
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
