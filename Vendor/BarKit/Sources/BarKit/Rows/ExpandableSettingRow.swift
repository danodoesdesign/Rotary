import SwiftUI

/// A `SettingRow` whose title and description can be clicked (or its help
/// button pressed) to reveal an explanatory tray beneath it, while the switch
/// stays put on the trailing edge. For settings that need more than a one-line
/// description: an integration that should show *how* it works.
///
/// Pass `nil` for `isOn` to hide the switch, which turns the row into a pure
/// help row: a title, a description, and a tray that explains them.
public struct ExpandableSettingRow<Detail: View>: View {
    let title: String
    let description: String
    let helpText: String
    let isOn: Binding<Bool>?
    @ViewBuilder let detail: Detail

    @State private var isExpanded: Bool
    @State private var isHovering = false

    public init(
        title: String,
        description: String,
        helpText: String = "Show how this works",
        isOn: Binding<Bool>?,
        initiallyExpanded: Bool = false,
        @ViewBuilder detail: () -> Detail
    ) {
        self.title = title
        self.description = description
        self.helpText = helpText
        self.isOn = isOn
        _isExpanded = State(initialValue: initiallyExpanded)
        self.detail = detail()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.flowSpacing) {
            HStack(alignment: .center, spacing: MenuTheme.Metrics.rowControlSpacing) {
                Button(action: toggleExpanded) {
                    VStack(alignment: .leading, spacing: MenuTheme.Metrics.labelSpacing) {
                        Text(title)
                        Text(description)
                            .font(MenuTheme.Typography.description)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(Text(verbatim: isExpanded ? "Expanded" : "Collapsed"))
                .accessibilityHint(Text(verbatim: "Shows how this works"))

                Button(action: toggleExpanded) {
                    Image(systemName: isExpanded ? "questionmark.circle.fill" : "questionmark.circle")
                        .font(MenuTheme.Typography.helpIcon)
                        .foregroundStyle(isExpanded ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .opacity(isHovering || isExpanded ? 1 : MenuTheme.Motion.helpIconIdleOpacity)
                }
                .buttonStyle(.plain)
                .help(helpText)
                .accessibilityLabel(helpText)

                if let isOn {
                    Toggle(isOn: isOn) { Text(title) }
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
            }
            .onHover { isHovering = $0 }

            if isExpanded {
                // Grows out from just under the row, like an option tray, while
                // the menu's height eases to fit (see `toggleExpanded`).
                GlassPanel { detail }
                    .transition(MenuTheme.Motion.trayTransition(anchor: .top))
            }
        }
    }

    private func toggleExpanded() {
        withAnimation(MenuTheme.Motion.reveal) {
            isExpanded.toggle()
        }
    }
}

#Preview("With switch") {
    @Previewable @State var isOn = true
    ExpandableSettingRow(title: "Follow dictation", description: "The mic follows you while you dictate", isOn: $isOn) {
        Text(verbatim: "Detail goes here")
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Help row") {
    ExpandableSettingRow(
        title: "How shortcuts work",
        description: "Only while the menu is open",
        isOn: nil,
        initiallyExpanded: true
    ) {
        Text(verbatim: "Detail goes here")
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
