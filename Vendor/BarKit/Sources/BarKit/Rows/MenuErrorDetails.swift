import SwiftUI

/// The original words of an error, for anyone who wants them, with a button to
/// copy them. The text scrolls in a fixed space, so its length never changes
/// the height of the menu.
public struct MenuErrorDetails: View {
    private let details: String

    public init(_ details: String) {
        self.details = details
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.labelSpacing) {
            ScrollView(.vertical) {
                Text(details)
                    .font(MenuTheme.Typography.description.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: MenuTheme.Metrics.errorDetailsHeight)
            MenuCopyButton(text: details, accessibilityLabel: "Copy the exact error")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Exact error")
    }
}

#Preview {
    MenuErrorDetails("Request failed with HTTP 500:\n{\"error\":\"the device did not answer\"}")
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
