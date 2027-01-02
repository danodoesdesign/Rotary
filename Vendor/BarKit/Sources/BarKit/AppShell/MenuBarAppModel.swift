import Observation

/// What the app shell needs from an app's root model: who the app is, whether
/// its menu bar item is shown, what it draws there, and how it starts and
/// stops. The app's own model conforms and keeps everything else to itself.
@MainActor
public protocol MenuBarAppModel: AnyObject, Observable {
    var identity: AppIdentity { get }
    var presence: MenuBarPresence { get }
    /// The symbol drawn in the menu bar right now, which may differ from the
    /// chosen one while the device is absent or busy.
    var statusSymbol: MenuBarSymbol { get }
    /// Whether the scene replaces the symbol with a compact progress indicator.
    var statusSymbolShowsActivity: Bool { get }
    /// Called once the app has finished launching.
    func start() async
    /// Called as the app terminates.
    func stop()
}

extension MenuBarAppModel {
    public var statusSymbolShowsActivity: Bool { false }
}
