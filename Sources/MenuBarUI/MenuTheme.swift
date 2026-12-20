import SwiftUI

/// Every shared number, colour, and animation in a menu, so the views read as
/// one system and a change lands everywhere at once. Seeded from Latte's
/// `MenuTheme`, trimmed to the tokens a generic menu-bar menu needs.
public enum MenuTheme {
    /// Menu layout: the popover width and the insets that line sections up.
    public enum Metrics {
        /// Overall popover width, matching the system Wi-Fi and Display menus.
        public static let width: CGFloat = 320
        /// Horizontal inset for section content and dividers.
        public static let contentInset: CGFloat = 14
        /// Horizontal inset for hover-highlighted rows; the row's own padding
        /// brings its text back in line with `contentInset`.
        public static let rowInset: CGFloat = 6
        public static let rowHorizontalPadding: CGFloat = 8
        public static let rowVerticalPadding: CGFloat = 5
        public static let rowCornerRadius: CGFloat = 6
        public static let verticalInset: CGFloat = 10
        public static let sectionSpacing: CGFloat = 8
        /// Vertical spacing between rows inside an expanded Settings section.
        public static let settingSpacing: CGFloat = 14
        /// Padding inside a `GlassPanel` tray.
        public static let trayPadding: CGFloat = 10
        public static let trayCornerRadius: CGFloat = 14
        /// Diameter of the round menu-bar icon swatches in Settings.
        public static let iconChoiceSize: CGFloat = 30
    }

    /// Geometry shared by the bar rows (sliders, level meters) so their icons
    /// and tracks line up. Seeded from Latte's `MenuTheme.Bar`.
    public enum Bar {
        public static let iconWidth: CGFloat = 18
        public static let buttonWidth: CGFloat = 18
        public static let spacing: CGFloat = 8
        public static let rowHeight: CGFloat = 24
        /// Nudge for the icons beside the bars: the slider's track sits a
        /// little above the centre of its frame.
        public static let iconLift: CGFloat = 2
        /// Level-history bars: the SF `waveform` bar language at menu scale.
        public static let levelBarWidth: CGFloat = 3
        public static let levelBarGap: CGFloat = 2
        /// A silent bar is still drawn as a dot this tall.
        public static let levelBarMinHeight: CGFloat = 2
        public static let levelBarMaxHeight: CGFloat = 22
    }

    public enum Palette {
        /// The label colour at an opacity: outlines, grids, and washes. Derived
        /// from the system label colour so it tracks light and dark mode.
        public static func label(_ opacity: Double) -> Color {
            Color(nsColor: .labelColor).opacity(opacity)
        }

        /// A hairline separator wash, for edges that should not use a full
        /// `Divider`.
        public static let hairline = label(0.12)
    }

    public enum Motion {
        /// Trays and disclosure sections opening.
        public static let reveal = Animation.snappy(duration: 0.28, extraBounce: 0.1)
        /// Small state changes: toggles, dimming, collapsing.
        public static let quick = Animation.snappy(duration: 0.2)
        /// Dots and handles gliding to a new position.
        public static let glide = Animation.snappy(duration: 0.35)
    }
}
