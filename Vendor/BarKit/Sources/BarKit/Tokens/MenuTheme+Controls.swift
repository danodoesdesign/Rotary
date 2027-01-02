import SwiftUI

// Tokens the controls need that the shared theme did not yet name. Each
// replaces a literal that the reference menus wrote by hand.

extension MenuTheme.Metrics {
    /// Gap between a module's round icon and its title block.
    public static let moduleLabelSpacing: CGFloat = 6
    /// Gap between a module's title and its status line.
    public static let moduleTextSpacing: CGFloat = 1
    /// Gap between an option's round icon and its caption inside a tray.
    public static let optionLabelSpacing: CGFloat = 4
    /// Horizontal gap between the round swatches of an icon picker.
    public static let iconChoiceSpacing: CGFloat = 8
    /// Gap between a text field and the buttons beside it.
    public static let fieldSpacing: CGFloat = 6
    /// Corner radius of a text-like chip such as the shortcut recorder.
    public static let fieldCornerRadius: CGFloat = 5
    /// Padding inside a text-like chip such as the shortcut recorder.
    public static let fieldHorizontalPadding: CGFloat = 8
    public static let fieldVerticalPadding: CGFloat = 3
    /// The ring drawn around a chip while it is recording.
    public static let fieldBorderWidth: CGFloat = 1
}

extension MenuTheme.Meter {
    /// How often the level meter samples its source: 20 Hz.
    public static let sampleInterval: TimeInterval = 0.05
    /// Samples kept in the history: enough for the track plus slack for
    /// wider layouts.
    public static let historyCapacity = 80
    /// Release per tick once the level drops, about 250 ms to fade a peak.
    public static let release: Float = 0.85
    /// Lift applied after the S-curve so speech peaks fill the row.
    public static let exaggerationLift: Float = 1.3
    /// Opacity of the tint for a bar carrying no sound while the meter is live.
    public static let silentBarOpacity: Double = 0.28
}

extension MenuTheme.Motion {
    /// Opacity of a Control Center style module whose feature is unavailable.
    public static let disabledModule: Double = 0.4
}

extension MenuTheme.Palette {
    /// The circle behind a selected icon choice, an active module, or a
    /// selected module option.
    public static let selectionFill = AnyShapeStyle(Color.accentColor)
    /// The circle behind an unselected one. Hierarchical, so it follows the
    /// surrounding foreground style.
    public static let idleFill = AnyShapeStyle(.quaternary)
    /// The idle circle inside a glass panel, where hierarchical styles turn
    /// vibrant and wash out; an explicit colour keeps it grey.
    public static let idleFillOnGlass = AnyShapeStyle(Color(nsColor: .quaternaryLabelColor))
    /// Glyphs drawn on `selectionFill`.
    public static let onSelection = AnyShapeStyle(Color.white)
}
