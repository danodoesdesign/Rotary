import Foundation
import RotaryCore

/// Rotary's persisted settings, with every UserDefaults key in one place,
/// mirroring Latte's `Preferences`. The key strings are part of the installed
/// contract and must not change.
///
/// Launch-at-login is deliberately absent: `SMAppService` is the source of
/// truth for it (see `RotaryModel.launchAtLoginEnabled`), so storing a copy
/// here could only drift from the real registration — exactly as in Latte.
@MainActor
final class Preferences {
    enum Key: String, CaseIterable {
        case menuBarSymbol = "menuBarSymbolName"
        case showOnlyWhileConnected
        case showWaveform
        /// Superseded by per-connection shortcuts; read once for migration.
        case buttonShortcut
        /// Superseded by `enabledConnections`; read once for migration.
        case wisprFlowEnabled
        /// Comma-separated `HandsetConnection` raw values.
        case enabledConnections
        case activeConnection
        case shortcutWisprFlow = "shortcut.wisprFlow"

        static func shortcut(for connection: HandsetConnection) -> Key {
            switch connection {
            case .wisprFlow: .shortcutWisprFlow
            }
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if defaults === UserDefaults.standard {
            Self.migrateLegacyDomainIfNeeded()
        }
    }

    func bool(_ key: Key, default fallback: Bool = false) -> Bool {
        defaults.object(forKey: key.rawValue) as? Bool ?? fallback
    }

    func set(_ value: Bool, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    func string(_ key: Key) -> String? {
        defaults.string(forKey: key.rawValue)
    }

    func set(_ value: String, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }
}
