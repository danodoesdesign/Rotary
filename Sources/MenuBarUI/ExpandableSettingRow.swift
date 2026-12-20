import SwiftUI

/// A `SettingRow` whose title and status can be clicked (or its help button
/// pressed) to reveal an explanatory tray beneath it, while the switch stays
/// put on the trailing edge. For settings that need more than a one-line
/// description — an integration that should show *how* it works.
public struct ExpandableSettingRow<Detail: View>: View {
    let title: String
    let description: String
    let helpText: String
    @Binding var isOn: Bool
    @ViewBuilder let detail: Detail

    @State private var isExpanded: Bool
    @State private var isHovering = false

    public init(
        title: String,
        description: String,
        helpText: String = "Show how this works",
        isOn: Binding<Bool>,
        initiallyExpanded: Bool = false,
        @ViewBuilder detail: () -> Detail
    ) {
        self.title = title
        self.description = description
        self.helpText = helpText
        _isOn = isOn
        _isExpanded = State(initialValue: initiallyExpanded)
        self.detail = detail()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Button(action: toggleExpanded) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                        Text(description)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                .accessibilityHint("Shows how this works")

                Button(action: toggleExpanded) {
                    Image(systemName: isExpanded ? "questionmark.circle.fill" : "questionmark.circle")
                        .foregroundStyle(isExpanded ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .opacity(isHovering || isExpanded ? 1 : 0.7)
                }
                .buttonStyle(.plain)
                .help(helpText)
                .accessibilityLabel(helpText)

                Toggle(isOn: $isOn) { Text(title) }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            .onHover { isHovering = $0 }

            if isExpanded {
                // Grows out from just under the row, like Latte's option trays,
                // while the menu's height eases to fit (see `toggleExpanded`).
                GlassPanel { detail }
                    .transition(.scale(scale: 0.6, anchor: .top).combined(with: .opacity))
            }
        }
    }

    private func toggleExpanded() {
        withAnimation(MenuTheme.Motion.reveal) {
            isExpanded.toggle()
        }
    }
}

#Preview {
    @Previewable @State var isOn = true
    ExpandableSettingRow(title: "Wispr Flow", description: "Mic follows the handset while you dictate", isOn: $isOn) {
        Text("Detail goes here")
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
