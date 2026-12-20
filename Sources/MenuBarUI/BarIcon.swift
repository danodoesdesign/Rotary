import SwiftUI

/// A small icon beside a bar row, sized to the row and lifted onto the track's
/// centre line. Ported from Latte's `BarIcon`.
public struct BarIcon: View {
    let systemImage: String
    var tint: Color

    public init(systemImage: String, tint: Color = .secondary) {
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        Image(systemName: systemImage)
            .foregroundStyle(tint)
            .frame(width: MenuTheme.Bar.buttonWidth, height: MenuTheme.Bar.rowHeight)
            .offset(y: -MenuTheme.Bar.iconLift)
    }
}

#Preview {
    HStack {
        BarIcon(systemImage: "mic.fill")
        BarIcon(systemImage: "waveform", tint: .accentColor)
    }
    .padding()
}
