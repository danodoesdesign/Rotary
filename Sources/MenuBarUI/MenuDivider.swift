import SwiftUI

/// An inset divider, matching the separators between sections of the Wi-Fi menu.
public struct MenuDivider: View {
    public init() {}

    public var body: some View {
        Divider()
            .padding(.horizontal, MenuTheme.Metrics.contentInset)
    }
}

#Preview {
    MenuDivider()
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
