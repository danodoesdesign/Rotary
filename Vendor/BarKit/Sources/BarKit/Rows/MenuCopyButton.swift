import AppKit
import SwiftUI

/// A small link that puts `text` on the clipboard, for an error or an address
/// someone will want to paste elsewhere. Say what it copies in
/// `accessibilityLabel` when the words around it don't.
public struct MenuCopyButton: View {
    private let text: String
    private let accessibilityLabel: String

    public init(text: String, accessibilityLabel: String = "Copy") {
        self.text = text
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        Button("Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        .buttonStyle(.link)
        .font(MenuTheme.Typography.description)
        .accessibilityLabel(accessibilityLabel)
    }
}

#Preview {
    MenuCopyButton(text: "https://example.com", accessibilityLabel: "Copy the address")
        .padding()
}
