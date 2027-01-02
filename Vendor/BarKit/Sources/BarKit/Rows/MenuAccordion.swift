import SwiftUI

/// A "Settings" row that expands in place, like "Other Networks" in the system
/// Wi-Fi menu, to reveal the less frequently used options.
///
/// The header, a `.menuRow` button with a chevron that rotates as it opens,
/// and the animated reveal are the reusable shell; the host supplies the body
/// through `content`, so this stays free of any one app's settings.
public struct MenuAccordion<Content: View>: View {
    private let title: String
    @ViewBuilder private let content: Content

    private let detail: String?
    private let expansion: Binding<Bool>?
    @State private var locallyExpanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var isExpanded: Bool { expansion?.wrappedValue ?? locallyExpanded }

    public init(
        title: String = "Settings",
        detail: String? = nil,
        initiallyExpanded: Bool = false,
        expansion: Binding<Bool>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.content = content()
        self.detail = detail
        self.expansion = expansion
        _locallyExpanded = State(initialValue: initiallyExpanded)
    }

    /// An accordion whose open state the host owns.
    public init(
        title: String = "Settings",
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title: title, expansion: isExpanded, content: content)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
            Button(action: toggleExpanded) {
                HStack {
                    Text(title)
                    Spacer()
                    if let detail, !isExpanded {
                        Text(verbatim: detail).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(MenuTheme.Typography.chevron)
                        .foregroundStyle(.secondary)
                        // A quarter turn is geometry, not a design token.
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.menuRow)
            .accessibilityValue(Text(verbatim: isExpanded ? "Expanded" : "Collapsed"))

            if isExpanded {
                VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
                    content
                }
                .padding(.top, MenuTheme.Metrics.accordionTopPadding)
                .padding(.bottom, MenuTheme.Metrics.accordionBottomPadding)
                .transition(.opacity)
            }
        }
    }

    private func toggleExpanded() {
        withAnimation(reduceMotion ? nil : MenuTheme.Motion.quick) {
            if let expansion { expansion.wrappedValue.toggle() } else { locallyExpanded.toggle() }
        }
    }
}

#Preview {
    @Previewable @State var isOn = true
    MenuAccordion(initiallyExpanded: true) {
        SettingRow(title: "Launch at login", isOn: $isOn)
            .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
        MenuActionRow("Calibrate…", shortcutHint: "⌘K") {}
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
