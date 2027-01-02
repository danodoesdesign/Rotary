import SwiftUI

/// A small icon beside a slider or meter row, sized to the row and lifted onto
/// the track's centre line.
public struct TrackIcon: View {
    let systemImage: String
    var tint: Color

    public init(systemImage: String, tint: Color = .secondary) {
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        Image(systemName: systemImage)
            .foregroundStyle(tint)
            .frame(width: MenuTheme.Track.buttonWidth, height: MenuTheme.Track.rowHeight)
            .offset(y: -MenuTheme.Track.iconLift)
    }
}

/// The clickable version: step buttons, a lock, a reset arrow.
public struct TrackIconButton: View {
    let systemImage: String
    var tint: Color
    let action: () -> Void

    public init(systemImage: String, tint: Color = .secondary, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            TrackIcon(systemImage: systemImage, tint: tint)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    HStack {
        TrackIcon(systemImage: "mic.fill")
        TrackIconButton(systemImage: "sun.min") {}
        TrackIconButton(systemImage: "lock.fill", tint: .accentColor) {}
        TrackIconButton(systemImage: "arrow.counterclockwise") {}
    }
    .padding()
}
