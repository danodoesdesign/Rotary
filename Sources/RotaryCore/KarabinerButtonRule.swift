import Foundation
import OSLog

/// One event in a Karabiner `to` list, as Rotary writes them.
public enum KarabinerEvent: Equatable, Sendable {
    /// Run a shell command.
    case shell(String)
    /// Pause for the given milliseconds (`vk_none` held down).
    case wait(milliseconds: Int)
    /// Press a key with Karabiner modifier names (`left_command`, …).
    case key(code: String, modifiers: [String])

    var json: [String: Any] {
        switch self {
        case .shell(let command):
            ["shell_command": command]
        case .wait(let milliseconds):
            ["key_code": "vk_none", "hold_down_milliseconds": milliseconds]
        case .key(let code, let modifiers):
            modifiers.isEmpty ? ["key_code": code] : ["key_code": code, "modifiers": modifiers]
        }
    }
}

/// Owns the Karabiner-Elements rule that turns the POP Phone's play/pause
/// button into "switch the mic to the handset, then start the chosen app".
/// Until Rotary captures the button itself, this rule *is* the button; Rotary
/// rewrites it whenever the target connection or its shortcut changes, and
/// Karabiner reloads the file on its own.
///
/// The rule is found by the fixed prefix of its description, so the rest of the
/// user's `karabiner.json` — other rules, other profiles, unrelated settings —
/// is carried through untouched.
public struct KarabinerButtonRule: Sendable {
    public static let descriptionPrefix = "Native Union POP Phone:"

    /// The rule's device match: the handset's consumer-control interface.
    private static func deviceCondition(vendorID: Int, productID: Int) -> [String: Any] {
        [
            "type": "device_if",
            "identifiers": [["vendor_id": vendorID, "product_id": productID, "is_consumer": true]],
        ]
    }

    public let configURL: URL
    private let logger = Logger(subsystem: "org.example.review.Rotary", category: "karabiner")

    public init(configURL: URL = KarabinerButtonRule.defaultConfigURL) {
        self.configURL = configURL
    }

    public static var defaultConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".config/karabiner/karabiner.json")
    }

    /// Whether Karabiner's config exists at all (Karabiner is installed and has run).
    public var isAvailable: Bool {
        FileManager.default.fileExists(atPath: configURL.path)
    }

    /// The `to` events currently written for the button, or `nil` if the rule
    /// is missing. Lets the model show what the button does today.
    public func currentEvents() throws -> [[String: Any]]? {
        let root = try load()
        guard let profile = Self.selectedProfile(in: root),
            let rules = profile["complex_modifications"].flatMap({ $0 as? [String: Any] })?["rules"]
                as? [[String: Any]],
            let rule = rules.first(where: Self.isButtonRule),
            let manipulator = (rule["manipulators"] as? [[String: Any]])?.first
        else { return nil }
        return manipulator["to"] as? [[String: Any]]
    }

    /// Writes the button rule with these events, replacing the existing rule or
    /// inserting a new one at the top of the selected profile.
    public func write(
        events: [KarabinerEvent],
        description: String,
        vendorID: Int = PopPhoneIdentifier.vendorID,
        productID: Int = PopPhoneIdentifier.productID
    ) throws {
        var root = try load()
        guard var profiles = root["profiles"] as? [[String: Any]] else { throw Failure.malformed }
        let index = profiles.firstIndex { $0["selected"] as? Bool == true } ?? 0
        guard profiles.indices.contains(index) else { throw Failure.malformed }
        var profile = profiles[index]
        var complex = profile["complex_modifications"] as? [String: Any] ?? [:]
        var rules = complex["rules"] as? [[String: Any]] ?? []

        let rule: [String: Any] = [
            "description": "\(Self.descriptionPrefix) \(description)",
            "manipulators": [
                [
                    "type": "basic",
                    "conditions": [Self.deviceCondition(vendorID: vendorID, productID: productID)],
                    "from": ["consumer_key_code": "play_or_pause", "modifiers": ["optional": ["any"]]],
                    "to": events.map(\.json),
                ] as [String: Any]
            ],
        ]

        if let existing = rules.firstIndex(where: Self.isButtonRule) {
            rules[existing] = rule
        } else {
            rules.insert(rule, at: 0)
        }
        complex["rules"] = rules
        profile["complex_modifications"] = complex
        profiles[index] = profile
        root["profiles"] = profiles
        try save(root)
        logger.notice("wrote button rule: \(description, privacy: .public)")
    }

    // MARK: Plumbing

    private static func isButtonRule(_ rule: [String: Any]) -> Bool {
        (rule["description"] as? String)?.hasPrefix(descriptionPrefix) == true
    }

    private static func selectedProfile(in root: [String: Any]) -> [String: Any]? {
        guard let profiles = root["profiles"] as? [[String: Any]] else { return nil }
        return profiles.first { $0["selected"] as? Bool == true } ?? profiles.first
    }

    private func load() throws -> [String: Any] {
        let data = try Data(contentsOf: configURL)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.malformed
        }
        return root
    }

    private func save(_ root: [String: Any]) throws {
        let data = try JSONSerialization.data(
            withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        // Atomic, so Karabiner never reloads a half-written file.
        try data.write(to: configURL, options: .atomic)
    }

    public enum Failure: Error {
        case malformed
    }
}
