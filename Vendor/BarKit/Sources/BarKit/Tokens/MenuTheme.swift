import SwiftUI

/// Every shared number, colour, and animation in a menu, so the views read as
/// one system and a change lands everywhere at once. Merged from the two apps
/// it was extracted from; app-only tokens live in extensions inside the app.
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
        /// Gap between a title and its description in rows, pickers, and the header.
        public static let labelSpacing: CGFloat = 2
        /// Title plus one status line, so the header never changes height when
        /// a busy indicator appears.
        public static let headerMinHeight: CGFloat = 34
        /// Padding inside a `GlassPanel` tray.
        public static let trayPadding: CGFloat = 10
        public static let trayCornerRadius: CGFloat = 14
        /// Diameter of the round menu-bar icon swatches in Settings.
        public static let iconChoiceSize: CGFloat = 30
        /// Diameter of a Control Center style module icon.
        public static let moduleIconSize: CGFloat = 44
        /// Diameter of an option icon inside a module tray.
        public static let optionIconSize: CGFloat = 32
        /// Horizontal spacing between modules in a row and options in a tray.
        public static let moduleSpacing: CGFloat = 4
        public static let moduleRowVerticalPadding: CGFloat = 4
        /// Vertical spacing between the parts of a flow step.
        public static let flowSpacing: CGFloat = 10
    }

    /// Geometry of a slider row, so icons, notches, and custom tracks line up.
    /// "Track" rather than "bar": inside BarKit, bar means the menu bar.
    public enum Track {
        public static let iconWidth: CGFloat = 18
        public static let buttonWidth: CGFloat = 18
        public static let spacing: CGFloat = 8
        public static let rowHeight: CGFloat = 24
        public static let rowSpacing: CGFloat = 10
        /// Half the system `.large` slider knob: the knob's centre runs from
        /// this inset to width minus this inset, and custom handles follow suit.
        public static let knobInset: CGFloat = 12
        public static let trackHeight: CGFloat = 6
        /// The system slider knob is a wide pill; custom handles match it.
        public static let handleWidth: CGFloat = 20
        public static let handleHeight: CGFloat = 16
        public static let handleCornerRadius: CGFloat = 7
        /// Nudge for the icons beside a slider: the track sits a little above
        /// the centre of its frame.
        public static let iconLift: CGFloat = 2
        /// Notches and position dots drawn inside a track.
        public static let notchSize: CGFloat = 5

        /// Horizontal position of a percentage within a track of `trackWidth`.
        public static func x(forPercent percent: Double, trackWidth: CGFloat) -> CGFloat {
            knobInset + CGFloat(min(max(percent, 0), 100) / 100) * (trackWidth - 2 * knobInset)
        }

        /// The percentage under a horizontal position, the inverse of `x(forPercent:)`.
        public static func percent(forX x: CGFloat, trackWidth: CGFloat) -> Double {
            let usable = max(trackWidth - 2 * knobInset, 1)
            return Double((x - knobInset) / usable) * 100
        }
    }

    /// Level-history bars: the SF `waveform` bar language at menu scale.
    public enum Meter {
        public static let barWidth: CGFloat = 3
        public static let barGap: CGFloat = 2
        /// A silent bar is still drawn as a dot this tall.
        public static let minHeight: CGFloat = 2
        public static let maxHeight: CGFloat = 22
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
        /// The fill behind a text-like control such as the shortcut recorder.
        public static let fieldFill = label(0.08)
    }

    public enum Motion {
        /// Trays and disclosure sections opening.
        public static let reveal = Animation.snappy(duration: 0.28, extraBounce: 0.1)
        /// Small state changes: toggles, dimming, collapsing.
        public static let quick = Animation.snappy(duration: 0.2)
        /// Dots and handles gliding to a new position.
        public static let glide = Animation.snappy(duration: 0.35)
        /// Opacity of a control whose device is absent: it recedes rather than
        /// disappearing, so the menu keeps its shape.
        public static let receded: Double = 0.45
        /// How long a flow's done state shows before the app dismisses it.
        public static let confirmationDwell: Duration = .seconds(1.2)

        /// A tray or flow growing out of its anchor and fading in.
        public static func trayTransition(anchor: UnitPoint = .top) -> AnyTransition {
            .scale(scale: 0.6, anchor: anchor).combined(with: .opacity)
        }
    }

    /// Type roles observed across the menus. Views name a role, never a size.
    public enum Typography {
        /// The header's device name and a flow step's title.
        public static let title = Font.body.bold()
        /// Status lines under a title, module status, option captions.
        public static let status = Font.subheadline
        /// Setting descriptions, notes, problems, and errors.
        public static let description = Font.footnote
        public static let moduleTitle = Font.callout.bold()
        public static let shortcutField = Font.callout
        public static let chevron = Font.footnote.weight(.semibold)
        public static let helpIcon = Font.subheadline
        public static let moduleIcon = Font.system(size: 17, weight: .medium)
        public static let optionIcon = Font.system(size: 14, weight: .medium)
        public static let choiceIcon = Font.system(size: 13, weight: .medium)
        /// Point size a pasted glyph is rendered at for the menu bar.
        public static let menuBarGlyphPointSize: CGFloat = 13
    }
}
