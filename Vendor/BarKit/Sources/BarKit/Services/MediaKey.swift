import AppKit

/// The keyboard's media keys as macOS reports them in `NSEvent.data1` of a
/// system-defined event (`NX_KEYTYPE_*`). Raw values are the key types.
public enum MediaKey: Int, Hashable, Sendable, CaseIterable {
    case volumeUp = 0
    case volumeDown = 1
    case brightnessUp = 2
    case brightnessDown = 3
    case mute = 7
    case play = 16
    case next = 17
    case previous = 18

    /// The key as a shortcut display shows it.
    public var name: String {
        switch self {
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .brightnessUp: "Brightness Up"
        case .brightnessDown: "Brightness Down"
        case .mute: "Mute"
        case .play: "Play/Pause"
        case .next: "Next"
        case .previous: "Previous"
        }
    }

    /// The subtype of a system-defined event that carries a media key
    /// (`NX_SUBTYPE_AUX_CONTROL_BUTTONS`).
    package static let auxiliaryControlSubtype: Int16 = 8

    /// Key-state values found in bits 8 to 15 of `data1`.
    private static let keyDownState = 0x0A
    private static let keyUpState = 0x0B

    /// Decodes a system-defined event: the key type sits in the high 16 bits
    /// of `data1` and the key state in bits 8 to 15. `nil` for any other event
    /// or an unknown key.
    package static func mediaKeyEvent(from event: NSEvent) -> (key: MediaKey, isDown: Bool)? {
        guard event.type == .systemDefined, event.subtype.rawValue == auxiliaryControlSubtype else { return nil }
        return mediaKeyEvent(data1: event.data1)
    }

    /// The decoding behind `mediaKeyEvent(from:)`, for callers that already
    /// hold the raw `data1` word.
    package static func mediaKeyEvent(data1: Int) -> (key: MediaKey, isDown: Bool)? {
        let keyType = (data1 & 0xFFFF_0000) >> 16
        let state = (data1 & 0xFF00) >> 8
        guard let key = MediaKey(rawValue: keyType) else { return nil }
        switch state {
        case keyDownState:
            return (key, true)
        case keyUpState:
            return (key, false)
        default:
            return nil
        }
    }
}
