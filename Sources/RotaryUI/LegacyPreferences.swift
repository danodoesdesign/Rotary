import Foundation

extension Preferences {
    static let legacyDomain = "org.example.review.Popover"

    /// Copies Rotary's keys from `legacy` into `defaults` when `defaults` holds
    /// none of them yet. Returns whether anything was copied.
    @discardableResult
    static func migrate(from legacy: [String: Any], into defaults: UserDefaults) -> Bool {
        // A shortcut's name ends with that of its app.
        let keys = Set(Key.allCases.map(\.rawValue)).union(legacy.keys.filter { $0.hasPrefix("shortcut.") })
        guard !keys.contains(where: { defaults.object(forKey: $0) != nil }) else { return false }
        var copied = false
        for key in keys {
            if let value = legacy[key] {
                defaults.set(value, forKey: key)
                copied = true
            }
        }
        return copied
    }

    @discardableResult
    static func migrateLegacyDomainIfNeeded() -> Bool {
        guard let legacy = UserDefaults.standard.persistentDomain(forName: legacyDomain) else { return false }
        return migrate(from: legacy, into: .standard)
    }
}
