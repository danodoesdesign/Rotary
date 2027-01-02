import AppKit
import BarKit
import BarKitDevices
import RotaryDevices
import SwiftUI

/// The Dock icon: the POP Phone on the grid, and a label so that nobody takes
/// this for Rotary itself.
struct PreviewIcon: View {
    var body: some View {
        GridSection(height: 206) {
            DeviceStage(.popPhone, isConnected: true)
                .padding(.bottom, 34)
        }
        .overlay(alignment: .bottom) {
            Text("PREVIEW")
                .font(.system(size: 25, weight: .heavy))
                .kerning(2)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(.orange)
        }
        .background(.white)
        // The shape and margins macOS draws its own icons with.
        .frame(width: 206, height: 206)
        .clipShape(.rect(cornerRadius: 46, style: .continuous))
        .frame(width: 256, height: 256)
        .environment(\.stillTime, 0)
        .environment(\.colorScheme, .light)
    }

    @MainActor
    static func image() -> NSImage? {
        let renderer = ImageRenderer(content: PreviewIcon())
        renderer.scale = 2
        return renderer.nsImage
    }
}

#Preview {
    PreviewIcon()
}
