import SwiftUI

// Tokens the row and header views need that the shared theme did not yet name.
// Each replaces a literal that the reference menus wrote by hand.

extension MenuTheme.Metrics {
    /// Horizontal gap between the header's title block and its busy indicator.
    public static let headerSpacing: CGFloat = 10
    /// Gap between the header's title and its status line: tighter than
    /// `labelSpacing`, as the reference menus drew it.
    public static let headerLabelSpacing: CGFloat = 1
    /// Gap between the header title and an accessory such as a help button.
    public static let headerAccessorySpacing: CGFloat = 5
    /// Height reserved for the small busy spinner, so its caption sits level
    /// with the status line beside it.
    public static let busyIndicatorHeight: CGFloat = 16
    /// Gap between a row's label, its help button, and its switch.
    public static let rowControlSpacing: CGFloat = 8
    /// Breathing room above and below an accordion's revealed content.
    public static let accordionTopPadding: CGFloat = 2
    public static let accordionBottomPadding: CGFloat = 6
    /// Fixed height of the scrolling text in `MenuErrorDetails`, so a long
    /// error never makes the menu taller than the screen.
    public static let errorDetailsHeight: CGFloat = 96
    /// The edge of a card drawn over the menu, such as `MenuErrorCard`.
    public static let cardBorderWidth: CGFloat = 1
}

extension MenuTheme.Motion {
    /// Opacity of a row's help icon while the pointer is elsewhere; it comes
    /// up to full on hover or while its tray is open.
    public static let helpIconIdleOpacity: Double = 0.7
}
