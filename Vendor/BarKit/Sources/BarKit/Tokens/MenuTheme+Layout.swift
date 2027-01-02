import SwiftUI

// Tokens the layout primitives need that the shared theme did not yet name.
// Each replaces a literal that the reference menus wrote by hand.

extension MenuTheme.Metrics {
    /// Width of the popover a `HelpButton` opens beside a title or a row.
    public static let popoverWidth: CGFloat = 300
    /// The soft shadow under a `GlassPanel` tray: its blur radius and how far
    /// it drops below the panel.
    public static let trayShadowRadius: CGFloat = 8
    public static let trayShadowOffset: CGFloat = 3
}

extension MenuTheme.Palette {
    /// The soft shadow under a `GlassPanel` tray. Black in both appearances:
    /// a shadow is an absence of light, not a label colour.
    public static let trayShadow = Color.black.opacity(0.14)
}
