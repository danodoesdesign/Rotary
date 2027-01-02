import SwiftUI

/// The "show only while connected" switch, bound to a `MenuBarPresence`. The
/// description tells the user how to get the item back once it hides, since
/// the menu itself will not be there to say so.
public struct ShowOnlyWhileConnectedRow: View {
    private let presence: MenuBarPresence
    private let deviceNoun: String
    private let appName: String

    /// - Parameters:
    ///   - deviceNoun: The device as it reads in a sentence, such as
    ///     "the display" or "a handset".
    ///   - appName: The app's name, as the user would open it.
    public init(presence: MenuBarPresence, deviceNoun: String, appName: String) {
        self.presence = presence
        self.deviceNoun = deviceNoun
        self.appName = appName
    }

    public var body: some View {
        SettingRow(
            title: "Show only while \(deviceNoun) is connected",
            description: "Open \(appName) again to bring it back.",
            isOn: Binding(
                get: { presence.showsOnlyWhileConnected },
                set: { presence.setShowsOnlyWhileConnected($0) }
            )
        )
    }
}

#Preview {
    let identity = AppIdentity(name: "Example", bundleIdentifier: "com.example.menubar").previewIdentity
    let defaults = UserDefaults(suiteName: identity.bundleIdentifier) ?? .standard
    ShowOnlyWhileConnectedRow(
        presence: MenuBarPresence(
            preferences: Preferences(defaults: defaults),
            key: SharedDefaultsKey.showOnlyWhileConnected,
            identity: identity
        ),
        deviceNoun: "the display",
        appName: identity.name
    )
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
