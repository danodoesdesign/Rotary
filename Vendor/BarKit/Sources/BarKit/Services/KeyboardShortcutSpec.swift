import AppKit

/// A global key combination: modifier flags plus either a hardware key code
/// or one of the keyboard's media keys.
///
/// The encoding is what consumers already store: `"<mods>:k<code>"` for a key
/// code, `"<mods>:bu"` and `"<mods>:bd"` for the brightness keys, and
/// `"<mods>:m<n>"` for any other media key. App defaults live in the apps.
public struct KeyboardShortcutSpec: Hashable, Sendable {
    public enum Key: Hashable, Sendable {
        case keyCode(UInt16)
        case mediaKey(MediaKey)
    }

    public var key: Key
    /// Raw `NSEvent.ModifierFlags`, restricted to ⌃⌥⇧⌘. The fn bit is ignored
    /// because macOS sets it for every function and arrow key on its own.
    public var modifiersRawValue: UInt

    public static let relevantModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    private static let functionKeyCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
    /// The key code of Esc, which cancels recording rather than becoming a
    /// shortcut.
    package static let escapeKeyCode: UInt16 = 53

    public init(key: Key, modifiers: NSEvent.ModifierFlags) {
        self.key = key
        self.modifiersRawValue = modifiers.intersection(Self.relevantModifiers).rawValue
    }

    public init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.init(key: .keyCode(keyCode), modifiers: modifiers)
    }

    public var modifiers: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiersRawValue)
    }

    // MARK: Persistence

    public var encoded: String {
        let keyPart: String
        switch key {
        case .keyCode(let code):
            keyPart = "k\(code)"
        case .mediaKey(.brightnessUp):
            keyPart = "bu"
        case .mediaKey(.brightnessDown):
            keyPart = "bd"
        case .mediaKey(let mediaKey):
            keyPart = "m\(mediaKey.rawValue)"
        }
        return "\(modifiersRawValue):\(keyPart)"
    }

    public init?(encoded: String) {
        let parts = encoded.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let raw = UInt(parts[0]) else { return nil }
        switch parts[1] {
        case "bu":
            key = .mediaKey(.brightnessUp)
        case "bd":
            key = .mediaKey(.brightnessDown)
        default:
            let keyPart = parts[1]
            if keyPart.hasPrefix("k"), let code = UInt16(keyPart.dropFirst()) {
                key = .keyCode(code)
            } else if keyPart.hasPrefix("m"), let value = Int(keyPart.dropFirst()),
                let mediaKey = MediaKey(rawValue: value)
            {
                key = .mediaKey(mediaKey)
            } else {
                return nil
            }
        }
        modifiersRawValue = NSEvent.ModifierFlags(rawValue: raw).intersection(Self.relevantModifiers).rawValue
    }

    // MARK: Display

    public var displayString: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + keyName
    }

    public var keyName: String {
        switch key {
        case .mediaKey(let mediaKey):
            mediaKey.name
        case .keyCode(let code):
            Self.keyNames[code] ?? "Key \(code)"
        }
    }

    /// Names for the keys people are likely to record, on a US layout.
    public static let keyNames: [UInt16: String] = [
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

    // MARK: Matching

    public func matches(keyCode: UInt16, modifiers eventModifiers: NSEvent.ModifierFlags) -> Bool {
        guard case .keyCode(let code) = key else { return false }
        return code == keyCode && eventModifiers.intersection(Self.relevantModifiers) == modifiers
    }

    public func matches(mediaKey: MediaKey, modifiers eventModifiers: NSEvent.ModifierFlags) -> Bool {
        guard case .mediaKey(let own) = key else { return false }
        return own == mediaKey && eventModifiers.intersection(Self.relevantModifiers) == modifiers
    }

    /// Builds a shortcut from a key event captured by the recorder; `nil` for
    /// a bare modifier or an unusable key. Ordinary keys need ⌃, ⌥, or ⌘ so a
    /// stray keystroke cannot become a system-wide shortcut; function keys
    /// and media keys may stand alone. Media keys arrive as system-defined
    /// events and only those in `allowedMediaKeys` are accepted, so an app
    /// cannot be made to swallow Play or Mute system-wide by recording them
    /// for something unrelated. None are allowed by default.
    public static func from(event: NSEvent, allowedMediaKeys: Set<MediaKey> = []) -> KeyboardShortcutSpec? {
        let modifiers = event.modifierFlags.intersection(relevantModifiers)
        switch event.type {
        case .keyDown:
            let hasStrongModifier = !modifiers.intersection([.control, .option, .command]).isEmpty
            guard hasStrongModifier || functionKeyCodes.contains(event.keyCode) else { return nil }
            return KeyboardShortcutSpec(key: .keyCode(event.keyCode), modifiers: modifiers)
        case .systemDefined:
            guard let (mediaKey, isDown) = MediaKey.mediaKeyEvent(from: event), isDown,
                allowedMediaKeys.contains(mediaKey)
            else {
                return nil
            }
            return KeyboardShortcutSpec(key: .mediaKey(mediaKey), modifiers: modifiers)
        default:
            return nil
        }
    }
}
