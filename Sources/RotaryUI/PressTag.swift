import MenuBarUI
import RotaryCore
import SwiftUI

/// The small tag in the corner of the device's panel that says its button is
/// pressed, or its handle squeezed.
struct PressTag: View {
    let device: ChosenDevice
    /// Lit up, for as long as the radio clicks.
    var isLit = false
    var isLetGo = false

    private var isTing: Bool { device == .ting }

    var body: some View {
        Label {
            Text(isTing ? (isLetGo ? "Let go" : "Squeezed") : "Button")
        } icon: {
            Image(systemName: icon)
        }
        .labelStyle(TagLabelStyle())
        .font(.caption.weight(.medium))
        .foregroundStyle(isLit ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        // Solid, for the device may be behind it.
        .background(isLit ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: .capsule)
        .overlay { Capsule().strokeBorder(MenuTheme.Palette.hairline) }
        // On at once, with the sound.
        .animation(isLit ? nil : .easeOut(duration: 0.2), value: isLit)
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        if isLit { return "dot.radiowaves.left.and.right" }
        return isTing ? "button.vertical.left.press" : "button.horizontal.top.press"
    }
}

private struct TagLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            configuration.title
        }
    }
}

extension EnvironmentValues {
    /// How much of the tag a still shows, 0…1, whatever the model says.
    @Entry package var stillPressTag: Double?
}

#Preview {
    VStack {
        PressTag(device: .popPhone)
        PressTag(device: .ting)
        PressTag(device: .ting, isLit: true)
    }
    .padding()
}
