import SwiftUI

/// The end state of a flow: the title row without a step label, then an
/// accent checkmark beside one confirmation sentence. It has no buttons; the
/// app dismisses it after `MenuTheme.Motion.confirmationDwell`. That timer
/// lives in the app's model, not here, so a stale confirmation never greets
/// the next open of the menu.
public struct MenuFlowDone: View {
    private let title: String
    private let message: String

    public init(title: String = "Done", message: String) {
        self.title = title
        self.message = message
    }

    public var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.flowSpacing) {
                Text(title)
                    .font(MenuTheme.Typography.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(alignment: .firstTextBaseline, spacing: MenuTheme.Metrics.headerAccessorySpacing) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(message)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(message)
    }
}

#Preview("Done") {
    MenuFlowDone(
        title: "Calibrated",
        message: "Minimum brightness saved. The display now follows the slider between 12% and 88%."
    )
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Default title") {
    MenuFlowDone(message: "Level applied.")
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
