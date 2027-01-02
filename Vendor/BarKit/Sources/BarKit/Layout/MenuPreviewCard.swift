import SwiftUI

extension View {
    /// Frame an embedded menu on the host window's material. Keeping the
    /// material behind the menu avoids applying vibrancy to its foreground.
    public func menuPreviewCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: MenuTheme.Metrics.trayCornerRadius)
        return background {
            shape.fill(.regularMaterial)
                .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
                .overlay { shape.strokeBorder(.separator) }
        }
    }
}
