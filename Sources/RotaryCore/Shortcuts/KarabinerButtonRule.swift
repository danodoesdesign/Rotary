import Foundation
import OSLog
import Synchronization

/// One event in a Karabiner `to` list, as Rotary writes them.
public enum KarabinerEvent: Equatable, Sendable {
    /// Run a shell command.
    case shell(String)
    /// Pause for the given milliseconds (`vk_none` held down).
    case wait(milliseconds: Int)
    /// Press a key with Karabiner modifier names (`left_command`, …).
    case key(code: String, modifiers: [String])
    /// Remember a number, for a `variable_if` condition to look at.
    case set(variable: String, value: Int)

    var json: [String: Any] {
        switch self {
        case .shell(let command):
            ["shell_command": command]
        case .wait(let milliseconds):
            ["key_code": "vk_none", "hold_down_milliseconds": milliseconds]
        case .key(let code, let modifiers):
            modifiers.isEmpty ? ["key_code": code] : ["key_code": code, "modifiers": modifiers]
        case .set(let variable, let value):
            ["set_variable": ["name": variable, "value": value]]
        }
    }
}

/// Owns the Karabiner-Elements rule that turns the POP Phone's play/pause
/// button into "switch the mic to the handset, then press the shortcut".
/// Until Rotary captures the button itself, this rule *is* the button; Rotary
/// rewrites it whenever a shortcut changes, and
/// Karabiner reloads the file on its own.
///
/// The button can do one thing on every press, or take turns: one thing to
/// start and another to stop. For that, Karabiner remembers whose turn it is.
///
/// Every press also posts a notification, and so does its end, so that Rotary can show it (see
/// `ButtonListener`).
///
/// The rule is found by the fixed prefix of its description, so the rest of the
/// user's `karabiner.json` — other rules, other profiles, unrelated settings —
/// is carried through untouched.
public final class KarabinerButtonRule: Sendable {
    public static let descriptionPrefix = "Native Union POP Phone:"

    /// What this rule's description starts with, and no other rule's.
    public let prefix: String
    /// Whether the rule goes when the app does, for one that isn't installed.
    public let isTemporary: Bool
    /// The file before this rule was first written, and as it was last written.
    private let files = Mutex<(before: Data, after: Data)?>(nil)

    /// The rule's device match: the handset's consumer-control interface.
    private static func deviceCondition(vendorID: Int, productID: Int) -> [String: Any] {
        [
            "type": "device_if",
            "identifiers": [["vendor_id": vendorID, "product_id": productID, "is_consumer": true]],
        ]
    }

    public let configURL: URL
    private let logger = Logger(subsystem: "org.example.review.Rotary", category: "karabiner")
    /// Changes one of Karabiner's variables from outside a rule.
    private let setVariable: @Sendable (String, Int) -> Void

    /// - Parameter setVariable: `nil` asks Karabiner itself, but only if the
    ///   rule goes into its real configuration.
    public init(
        configURL: URL = KarabinerButtonRule.defaultConfigURL, prefix: String = descriptionPrefix,
        isTemporary: Bool = false, setVariable: (@Sendable (String, Int) -> Void)? = nil
    ) {
        self.configURL = configURL
        self.prefix = prefix
        self.isTemporary = isTemporary
        let isReal = configURL == Self.defaultConfigURL
        self.setVariable = setVariable ?? { name, value in
            if isReal { KarabinerCommand.setVariable(name, to: value) }
        }
    }

    /// The variable that is 1 between the press that starts and the one that
    /// stops. Each rule has its own.
    var turn: String {
        "rotary_started_" + letters
    }

    /// The notification that each press posts.
    public var pressNotification: String {
        "org.example.review.rotary.pressed." + letters
    }

    /// The notification for when the phone says that a press is over.
    public var letGoNotification: String {
        "org.example.review.rotary.letgo." + letters
    }

    private var letters: String {
        prefix.lowercased().filter { $0.isASCII && $0.isLetter }
    }

    /// The events with word of the press in front. It shares a command with
    /// one that is there already, and holds nothing up.
    private func announced(_ events: [KarabinerEvent]) -> [KarabinerEvent] {
        let command = "/usr/bin/notifyutil -p \(pressNotification)"
        guard case .shell(let first) = events.first else { return [.shell(command)] + events }
        return [.shell("\(command) & \(first)")] + events.dropFirst()
    }

    /// Makes the next press the one that starts.
    public func startOver() {
        setVariable(turn, 0)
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
            let rule = rules.first(where: isButtonRule),
            let manipulator = (rule["manipulators"] as? [[String: Any]])?.first
        else { return nil }
        return manipulator["to"] as? [[String: Any]]
    }

    /// Writes the button rule, replacing the existing rule or inserting a new
    /// one at the top of the selected profile.
    /// - Parameters:
    ///   - events: What a press does or, if they take turns, the first press.
    ///   - stopping: What the next press does. `nil` if every press is the same.
    public func write(
        events: [KarabinerEvent],
        stopping: [KarabinerEvent]? = nil,
        description: String,
        vendorID: Int = PopPhoneIdentifier.vendorID,
        productID: Int = PopPhoneIdentifier.productID
    ) throws {
        let before = try Data(contentsOf: configURL)
        var root = try load()
        guard var profiles = root["profiles"] as? [[String: Any]] else { throw Failure.malformed }
        let index = profiles.firstIndex { $0["selected"] as? Bool == true } ?? 0
        guard profiles.indices.contains(index) else { throw Failure.malformed }
        var profile = profiles[index]
        var complex = profile["complex_modifications"] as? [String: Any] ?? [:]
        var rules = complex["rules"] as? [[String: Any]] ?? []

        let device = Self.deviceCondition(vendorID: vendorID, productID: productID)
        func manipulator(_ events: [KarabinerEvent], if conditions: [[String: Any]] = []) -> [String: Any] {
            [
                "type": "basic",
                "conditions": [device] + conditions,
                "from": ["consumer_key_code": "play_or_pause", "modifiers": ["optional": ["any"]]],
                "to": events.map(\.json),
                "to_after_key_up": [KarabinerEvent.shell("/usr/bin/notifyutil -p \(letGoNotification)").json],
            ]
        }
        let manipulators: [[String: Any]]
        if let stopping {
            // Karabiner uses the first that fits.
            manipulators = [
                manipulator(
                    [.set(variable: turn, value: 0)] + announced(stopping),
                    if: [["type": "variable_if", "name": turn, "value": 1]]),
                manipulator([.set(variable: turn, value: 1)] + announced(events)),
            ]
        } else {
            manipulators = [manipulator(announced(events))]
        }
        let rule: [String: Any] = [
            "description": "\(prefix) \(description)",
            "manipulators": manipulators,
        ]

        let isNew = !rules.contains(where: isButtonRule)
        if let existing = rules.firstIndex(where: isButtonRule) {
            rules[existing] = rule
        } else {
            rules.insert(rule, at: 0)
        }
        complex["rules"] = rules
        profile["complex_modifications"] = complex
        profiles[index] = profile
        root["profiles"] = profiles
        let after = try save(root)
        files.withLock { files in
            // Somebody else may have changed the file in between.
            let isOurs = files?.after == before
            files = isNew ? (before, after) : isOurs ? files.map { ($0.before, after) } : nil
        }
        startOver()
        logger.notice("wrote button rule: \(description, privacy: .public)")
    }

    /// Takes the rule out again and leaves everything else. If nobody has
    /// changed the file since, it goes back to exactly what it was.
    public func remove() throws {
        guard isAvailable else { return }
        startOver()
        let files = files.withLock { files in
            defer { files = nil }
            return files
        }
        if let files, try Data(contentsOf: configURL) == files.after {
            return try files.before.write(to: configURL, options: .atomic)
        }
        var root = try load()
        guard var profiles = root["profiles"] as? [[String: Any]] else { throw Failure.malformed }
        var hasChanged = false
        for index in profiles.indices {
            guard var complex = profiles[index]["complex_modifications"] as? [String: Any],
                let rules = complex["rules"] as? [[String: Any]], rules.contains(where: isButtonRule)
            else { continue }
            complex["rules"] = rules.filter { !isButtonRule($0) }
            profiles[index]["complex_modifications"] = complex
            hasChanged = true
        }
        guard hasChanged else { return }
        root["profiles"] = profiles
        _ = try save(root)
        logger.notice("removed the button rule")
    }

    // MARK: Plumbing

    private func isButtonRule(_ rule: [String: Any]) -> Bool {
        (rule["description"] as? String)?.hasPrefix(prefix) == true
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

    private func save(_ root: [String: Any]) throws -> Data {
        let data = try JSONSerialization.data(
            withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        // Atomic, so Karabiner never reloads a half-written file.
        try data.write(to: configURL, options: .atomic)
        return data
    }

    public enum Failure: Error {
        case malformed
    }
}
