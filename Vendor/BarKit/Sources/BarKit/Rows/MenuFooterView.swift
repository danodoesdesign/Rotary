import SwiftUI

/// The action rows at the bottom of a menu: Refresh (⌘R) and Quit (⌘Q). The
/// host supplies the app name and the two actions, so the footer stays generic.
/// The shortcuts only work while the menu is open.
public struct MenuFooterView: View {
    let appName: String
    var isRefreshDisabled: Bool
    let onRefresh: () -> Void
    let onQuit: () -> Void

    public init(
        appName: String,
        isRefreshDisabled: Bool = false,
        onRefresh: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.appName = appName
        self.isRefreshDisabled = isRefreshDisabled
        self.onRefresh = onRefresh
        self.onQuit = onQuit
    }

    public var body: some View {
        VStack(spacing: 0) {
            Button(action: onRefresh) {
                HStack {
                    Text(verbatim: "Refresh")
                    Spacer()
                    Text(verbatim: "⌘R")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .keyboardShortcut("r")
            .disabled(isRefreshDisabled)

            Button(action: onQuit) {
                HStack {
                    Text(verbatim: "Quit \(appName)")
                    Spacer()
                    Text(verbatim: "⌘Q")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .keyboardShortcut("q")
        }
        .buttonStyle(.menuRow)
    }
}

#Preview {
    MenuFooterView(appName: "Example", onRefresh: {}, onQuit: {})
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
