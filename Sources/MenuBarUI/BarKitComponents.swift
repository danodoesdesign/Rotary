import BarKit
import SwiftUI

/// Keep existing MenuBarUI names available while BarKit owns the shared views.
public typealias BarIcon = BarKit.TrackIcon
public typealias ExpandableSettingRow<Detail: View> = BarKit.ExpandableSettingRow<Detail>
public typealias GlassPanel<Content: View> = BarKit.GlassPanel<Content>
public typealias LevelHistoryBars = BarKit.LevelHistoryBars
public typealias MenuBarSymbol = BarKit.MenuBarSymbol
public typealias MenuDivider = BarKit.MenuDivider
public typealias MenuFooterView = BarKit.MenuFooterView
public typealias MenuRowButtonStyle = BarKit.MenuRowButtonStyle
public typealias SettingRow = BarKit.SettingRow
public typealias SettingsDisclosureView<Content: View> = BarKit.MenuAccordion<Content>

public enum MenuTheme {
    public typealias Metrics = BarKit.MenuTheme.Metrics
    public typealias Palette = BarKit.MenuTheme.Palette
    public typealias Motion = BarKit.MenuTheme.Motion

    public enum Bar {
        public static let iconWidth = BarKit.MenuTheme.Track.iconWidth
        public static let buttonWidth = BarKit.MenuTheme.Track.buttonWidth
        public static let spacing = BarKit.MenuTheme.Track.spacing
        public static let rowHeight = BarKit.MenuTheme.Track.rowHeight
        public static let iconLift = BarKit.MenuTheme.Track.iconLift
        public static let levelBarWidth = BarKit.MenuTheme.Meter.barWidth
        public static let levelBarGap = BarKit.MenuTheme.Meter.barGap
        public static let levelBarMinHeight = BarKit.MenuTheme.Meter.minHeight
        public static let levelBarMaxHeight = BarKit.MenuTheme.Meter.maxHeight
    }
}

/// Preserve the original subtitle argument for existing callers.
public struct MenuBarIconPicker: View {
    private let picker: BarKit.MenuBarIconPicker

    public init(
        title: String = "Menu bar icon", subtitle: String = "Pick a preset or choose any SF Symbol.",
        presets: [String], current: MenuBarSymbol, apply: @escaping (String) -> Bool
    ) {
        picker = BarKit.MenuBarIconPicker(
            title: title, description: subtitle, presets: presets, current: current, apply: apply)
    }

    public var body: some View { picker }
}
