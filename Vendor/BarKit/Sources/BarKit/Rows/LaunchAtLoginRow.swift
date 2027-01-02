import SwiftUI

/// The launch-at-login switch, bound to a `LoginItemController` so the row
/// always shows the real registration and snaps back when a change fails.
public struct LaunchAtLoginRow: View {
    private let controller: LoginItemController
    private let title: String

    public init(controller: LoginItemController, title: String = "Launch at login") {
        self.controller = controller
        self.title = title
    }

    public var body: some View {
        SettingRow(
            title: title,
            isOn: Binding(
                get: { controller.isEnabled },
                set: { controller.setEnabled($0) }
            )
        )
    }
}

#Preview {
    LaunchAtLoginRow(
        controller: LoginItemController(
            loginItem: NullLoginItem(),
            identity: AppIdentity(name: "Example", bundleIdentifier: "com.example.menubar").previewIdentity
        )
    )
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
