import SwiftUI

// Tokens for the dotted well: the grid a menu shows something movable on.

extension MenuTheme {
    /// Geometry of a `GridSection`: the dotted, rounded well that a display
    /// arrangement is dragged around on, or that a device hovers over.
    public enum Grid {
        /// Distance between the centres of neighbouring dots.
        public static let spacing: CGFloat = 10
        /// Diameter of a dot.
        public static let dotSize: CGFloat = 1.5
        public static let cornerRadius: CGFloat = 10
        /// Height of a full-width section; its width is the content width.
        public static let sectionHeight: CGFloat = 168
    }
}

extension MenuTheme.Palette {
    /// The fill of a `GridSection`: a shade darker than the menu in both
    /// appearances, so the section reads as cut into it.
    public static let gridWell = Color.black.opacity(0.10)
    /// The dots of a `DotGrid`.
    public static let gridDot = label(0.18)
}
