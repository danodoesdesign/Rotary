/// A `UserDefaults` key an app declares as an enum case. Services take their
/// key as a parameter rather than naming one, so an app keeps whatever
/// spelling it shipped with.
public protocol DefaultsKey: RawRepresentable<String>, Sendable {}

/// The keys the kit's own example and services use by default. The raw
/// strings are the kit's spelling, not a contract shared with any app: an app
/// adopts one by passing the case to a service, and an app whose stored
/// setting already uses a different spelling passes its own `DefaultsKey`
/// instead, so the setting survives the move to the kit.
public enum SharedDefaultsKey: String, DefaultsKey {
    /// The encoded `MenuBarSymbol` chosen in Settings.
    case menuBarSymbol = "menuBarSymbolName"
    /// Whether the menu bar item hides while the device is disconnected.
    case showOnlyWhileConnected
    /// Whether the app's global keyboard shortcuts are active.
    case globalShortcutsEnabled
}
