import SwiftUI

/// The body of an expanded Settings section: groups of settings, each at the
/// row's horizontal padding so their text lines up with the header, separated
/// by hairline dividers that land on the same line.
///
/// Each top-level child of `content` is one group (including the children of
/// an `if` or a `ForEach`). Put related toggles in one `VStack` so they share
/// a group without a divider between them. The breathing room above and
/// below the stack comes from the `MenuAccordion` that reveals it, not from
/// the stack itself.
public struct SettingsStack<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
            Group(subviews: content) { subviews in
                ForEach(subviews) { subview in
                    if subview.id != subviews.first?.id {
                        Divider()
                            .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
                    }
                    subview
                        .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
                }
            }
        }
    }
}

#Preview {
    SettingsStack {
        Text(verbatim: "Shortcut")
        Text(verbatim: "Menu bar icon")
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
            Toggle(isOn: .constant(true)) { Text(verbatim: "Launch at login") }
            Toggle(isOn: .constant(false)) { Text(verbatim: "Show only while connected") }
        }
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
