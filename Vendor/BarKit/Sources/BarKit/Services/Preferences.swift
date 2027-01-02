import Foundation

/// Typed access to an app's persisted settings, keyed by `DefaultsKey`. An
/// unset value is distinguishable from `false` or an empty string, so a
/// setting can default to on the first time an app runs.
@MainActor
public final class Preferences {
    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The stored bool, or `fallback` when the key has never been set. Reads
    /// the object rather than `bool(forKey:)` so unset and `false` differ.
    public func bool(_ key: some DefaultsKey, default fallback: Bool = false) -> Bool {
        defaults.object(forKey: key.rawValue) as? Bool ?? fallback
    }

    public func set(_ value: Bool, for key: some DefaultsKey) {
        defaults.set(value, forKey: key.rawValue)
    }

    public func string(_ key: some DefaultsKey) -> String? {
        string(forRawKey: key.rawValue)
    }

    /// Stores the string; `nil` removes the key.
    public func set(_ value: String?, for key: some DefaultsKey) {
        set(value, forRawKey: key.rawValue)
    }

    public func remove(_ key: some DefaultsKey) {
        defaults.removeObject(forKey: key.rawValue)
    }

    /// For keys built at run time, such as one per device pair.
    public func string(forRawKey rawKey: String) -> String? {
        defaults.string(forKey: rawKey)
    }

    /// Stores the string under a run-time key; `nil` removes it.
    public func set(_ value: String?, forRawKey rawKey: String) {
        if let value {
            defaults.set(value, forKey: rawKey)
        } else {
            defaults.removeObject(forKey: rawKey)
        }
    }
}
