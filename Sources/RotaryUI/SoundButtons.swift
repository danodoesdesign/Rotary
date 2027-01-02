import RotaryCore
import SwiftUI

/// Whether the Mac uses the device as its microphone and, for the POP Phone,
/// its speaker. A click moves the sound there, and another one back.
struct SoundButtons: View {
    let model: RotaryModel
    var diameter: CGFloat = 24

    var body: some View {
        if let sound = model.sound {
            ForEach(model.soundSides, id: \.self) { side in
                button(side, isOn: sound.using.contains(side), back: sound.usualNames[side], sound: sound)
                    .disabled(!sound.available.contains(side))
            }
        }
    }

    private func button(_ side: SoundSide, isOn: Bool, back: String?, sound: SoundSwitch) -> some View {
        Button {
            sound.toggle(side)
        } label: {
            Image(systemName: side == .input ? "mic.fill" : "speaker.wave.2.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                .frame(width: diameter, height: diameter)
                .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(help(side, isOn: isOn, back: back, isAvailable: sound.available.contains(side)))
        .accessibilityLabel(side == .input ? "Mac’s microphone" : "Mac’s speaker")
        .accessibilityValue(isOn ? model.deviceName : back ?? "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func help(_ side: SoundSide, isOn: Bool, back: String?, isAvailable: Bool) -> String {
        guard isAvailable else { return "Plug in the \(model.deviceName) to use it for the Mac’s sound" }
        if isOn { return back.map { "Go back to \($0)" } ?? "The Mac uses the \(model.deviceName)" }
        return side == .input
            ? "Use the \(model.deviceName) as the Mac’s microphone" : "Play the Mac’s sound on the \(model.deviceName)"
    }
}
