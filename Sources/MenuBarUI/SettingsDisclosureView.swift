import SwiftUI

/// A "Settings" row that expands in place, like "Other Networks" in the system
/// Wi-Fi menu, to reveal the less frequently used options.
///
/// The header — a `.menuRow` button with a chevron that rotates as it opens —
/// and the animated reveal are the reusable shell; the host supplies the body
/// through `content`, so this stays free of any one app's settings.
public struct SettingsDisclosureView<Content: View>: View {
    private let title: String
    @ViewBuilder private let content: Content

    @State private var isExpanded: Bool

    public init(
        title: String = "Settings",
        initiallyExpanded: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.content = content()
        _isExpanded = State(initialValue: initiallyExpanded)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
            Button(action: toggleExpanded) {
                HStack {
                    Text(title)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.menuRow)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

            if isExpanded {
                VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
                    content
                }
                .padding(.top, 2)
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
    }

    private func toggleExpanded() {
        withAnimation(MenuTheme.Motion.quick) {
            isExpanded.toggle()
        }
    }
}

#Preview {
    SettingsDisclosureView(initiallyExpanded: true) {
        Text("Body")
            .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
