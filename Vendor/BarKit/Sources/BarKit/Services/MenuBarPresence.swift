import AppKit
import OSLog
import Observation

/// Whether the menu bar item is shown, honouring the "only while connected"
/// setting and a reveal while disconnected. The app sets `isConnected` as its
/// device comes and goes; `isVisible` drives `MenuBarExtra`'s `isInserted`
/// through the binding in `MenuBarPresence+Binding.swift`.
@Observable
@MainActor
public final class MenuBarPresence {
    /// Set by the app as its device connects and disconnects.
    public var isConnected = false {
        didSet {
            // A connection spends the reveal: from here the setting rules again.
            if isConnected {
                isRevealedWhileDisconnected = false
            }
        }
    }
    /// When on, the item hides while nothing is connected. Loaded from the
    /// app's key and persisted by `setShowsOnlyWhileConnected(_:)`.
    public private(set) var showsOnlyWhileConnected: Bool
    /// The item was asked for while nothing is connected, by reopening the
    /// app or by turning the "only while connected" setting on. It stays
    /// until the device next connects and disconnects.
    public private(set) var isRevealedWhileDisconnected = false

    /// What the app does when the user ⌘-drags the item out of the menu bar.
    /// A menu-bar-only app has no other window, so by default it logs and
    /// quits like the system extras do.
    @ObservationIgnored public var onRemoved: @MainActor () -> Void

    private let preferences: Preferences
    private let key: any DefaultsKey
    private let logger: Logger

    /// - Parameter key: Where the setting is stored. Pass
    ///   `SharedDefaultsKey.showOnlyWhileConnected` to adopt the kit's
    ///   spelling, or the app's own key for a setting it already ships.
    public init(
        preferences: Preferences,
        key: any DefaultsKey,
        identity: AppIdentity
    ) {
        self.preferences = preferences
        self.key = key
        let logger = identity.logger(category: "presence")
        self.logger = logger
        showsOnlyWhileConnected = preferences.bool(key)
        onRemoved = {
            logger.notice("Menu bar item removed by the user; quitting")
            NSApplication.shared.terminate(nil)
        }
    }

    /// Whether the menu bar item is shown at all.
    public var isVisible: Bool {
        !showsOnlyWhileConnected || isConnected || isRevealedWhileDisconnected
    }

    /// Persists the setting. Turned on while disconnected, the item must not
    /// vanish under the pointer: it stays until the device next connects and
    /// disconnects.
    public func setShowsOnlyWhileConnected(_ isEnabled: Bool) {
        showsOnlyWhileConnected = isEnabled
        preferences.set(isEnabled, for: key)
        isRevealedWhileDisconnected = isEnabled && !isConnected
    }

    /// The way back when the item is hidden: opening the app while it is
    /// already running (Finder, Spotlight, Launchpad, `open -a`) shows the
    /// item until the device next disconnects. Wired to
    /// `applicationShouldHandleReopen` by `MenuBarAppDelegate`.
    public func reveal() {
        guard !isConnected, showsOnlyWhileConnected else { return }
        logger.notice("Reopened while hidden; showing the menu bar item until the next disconnect")
        isRevealedWhileDisconnected = true
    }

    /// Called when the user ⌘-drags the item out of the menu bar.
    public func itemWasRemoved() {
        onRemoved()
    }
}
