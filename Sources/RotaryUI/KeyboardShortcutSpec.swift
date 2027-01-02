import AppKit
import RotaryCore

/// A key combination: modifier flags plus a hardware key code, or modifiers
/// alone, which some apps use for push-to-talk. Adapted from
/// Latte's `KeyboardShortcutSpec`, trimmed to a plain key shortcut — Rotary
/// has no brightness media keys — but keeping the same encoding, display, and
/// `from(event:)` recording rules so the recorder field ports unchanged.
struct KeyboardShortcutSpec: Hashable, Sendable {
    /// A hardware key code, or `nil` for modifiers alone.
    let keyCode: UInt16?
    /// Raw `NSEvent.ModifierFlags`, restricted to ⌃⌥⇧⌘. The fn bit only counts
    /// for modifiers alone, because macOS sets it for every function and arrow
    /// key on its own.
    let modifiersRawValue: UInt

    static let relevantModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    private static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiersRawValue = modifiers.intersection(Self.relevantModifiers).rawValue
    }

    /// `nil` if there is nothing to press.
    init?(keyCode: UInt16?, modifiers: NSEvent.ModifierFlags) {
        if let keyCode {
            self.init(keyCode: keyCode, modifiers: modifiers)
        } else {
            let modifiers = modifiers.intersection(Self.relevantModifiers.union(.function))
            guard !modifiers.isEmpty else { return nil }
            self.init(modifiersAlone: modifiers)
        }
    }

    private init(modifiersAlone modifiers: NSEvent.ModifierFlags) {
        keyCode = nil
        modifiersRawValue = modifiers.rawValue
    }

    var modifiers: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiersRawValue)
    }

    /// The out-of-the-box shortcut sent for the POP Phone button: ⌥⌘P.
    static let defaultButtonShortcut = KeyboardShortcutSpec(keyCode: 35, modifiers: [.command, .option])

    // MARK: Persistence

    var encoded: String {
        "\(modifiersRawValue):" + (keyCode.map { "k\($0)" } ?? "m")
    }

    init?(encoded: String) {
        let parts = encoded.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let raw = UInt(parts[0]) else { return nil }
        let code = parts[1].hasPrefix("k") ? UInt16(parts[1].dropFirst()) : nil
        guard code != nil || parts[1] == "m" else { return nil }
        self.init(keyCode: code, modifiers: NSEvent.ModifierFlags(rawValue: raw))
    }

    // MARK: Display

    var displayString: String {
        var text = modifiers.contains(.function) ? "fn" : ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + keyName
    }

    var keyName: String {
        keyCode.map { Self.keyNames[$0] ?? RemoteKeyGroup.names[$0] ?? "Key \($0)" } ?? ""
    }

    /// The keys to press for it.
    var chord: KeyChord {
        KeyChord(flags: CGEventFlags(rawValue: UInt64(modifiersRawValue)), key: keyCode)
    }

    /// Names for the keys people are likely to record, on a US layout.
    private static let keyNames: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8",
        101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        126: "↑", 125: "↓", 123: "←", 124: "→", 49: "Space", 36: "Return", 48: "Tab", 51: "Delete",
        53: "Esc", 116: "Page Up", 121: "Page Down", 115: "Home", 119: "End",
        18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
        27: "-", 24: "=", 33: "[", 30: "]", 42: "\\", 41: ";", 39: "'", 43: ",", 47: ".", 44: "/", 50: "`",
        0: "A", 11: "B", 8: "C", 2: "D", 14: "E", 3: "F", 5: "G", 4: "H", 34: "I", 38: "J", 40: "K",
        37: "L", 46: "M", 45: "N", 31: "O", 35: "P", 12: "Q", 15: "R", 1: "S", 17: "T", 32: "U",
        9: "V", 13: "W", 7: "X", 16: "Y", 6: "Z",
    ]

    // MARK: Karabiner

    /// The shortcut as Karabiner-Elements names it (`key_code` + modifiers),
    /// or `nil` for a key Rotary doesn't know how to name.
    var karabinerEvent: KarabinerEvent? {
        var names: [String] = []
        if modifiers.contains(.function) { names.append("fn") }
        if modifiers.contains(.control) { names.append("left_control") }
        if modifiers.contains(.option) { names.append("left_option") }
        if modifiers.contains(.shift) { names.append("left_shift") }
        if modifiers.contains(.command) { names.append("left_command") }
        // Of modifiers alone, the last is the key.
        guard let code = keyCode.map({ Self.karabinerKeyCodes[$0] }) ?? names.popLast() else { return nil }
        return .key(code: code, modifiers: names)
    }

    private static let karabinerKeyCodes: [UInt16: String] = {
        var codes: [UInt16: String] = [
            126: "up_arrow", 125: "down_arrow", 123: "left_arrow", 124: "right_arrow",
            49: "spacebar", 36: "return_or_enter", 48: "tab", 51: "delete_or_backspace",
            53: "escape", 116: "page_up", 121: "page_down", 115: "home", 119: "end",
            27: "hyphen", 24: "equal_sign", 33: "open_bracket", 30: "close_bracket", 42: "backslash",
            41: "semicolon", 39: "quote", 43: "comma", 47: "period", 44: "slash", 50: "grave_accent_and_tilde",
        ]
        for (code, name) in keyNames {
            if name.count == 1, let scalar = name.unicodeScalars.first, scalar.properties.isAlphabetic {
                codes[code] = name.lowercased()
            } else if name.count == 1, let digit = Int(name) {
                codes[code] = String(digit)
            } else if name.hasPrefix("F"), let number = Int(name.dropFirst()) {
                codes[code] = "f\(number)"
            }
        }
        return codes
    }()

    // MARK: Matching

    func matches(keyCode candidate: UInt16, modifiers eventModifiers: NSEvent.ModifierFlags) -> Bool {
        candidate == keyCode && eventModifiers.intersection(Self.relevantModifiers) == modifiers
    }

    /// Builds a shortcut from a key event captured by the recorder; `nil` for a
    /// bare modifier or an unusable key. Ordinary keys need ⌃, ⌥, or ⌘ so a
    /// stray keystroke cannot become a shortcut; function keys may stand alone.
    static func from(event: NSEvent) -> KeyboardShortcutSpec? {
        guard event.type == .keyDown else { return nil }
        let modifiers = event.modifierFlags.intersection(relevantModifiers)
        let hasStrongModifier = !modifiers.intersection([.control, .option, .command]).isEmpty
        guard hasStrongModifier || functionKeyCodes.contains(event.keyCode) else { return nil }
        return KeyboardShortcutSpec(keyCode: event.keyCode, modifiers: modifiers)
    }
}
