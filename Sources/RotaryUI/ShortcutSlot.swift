/// A moment at which a device can press a shortcut.
enum ShortcutSlot: CaseIterable, Sendable {
    /// One press of the button starts, the next one stops.
    case popPhoneStart, popPhoneStop
    /// For as long as the button is held.
    case popPhoneHold
    case popPhoneDown, popPhoneUp
    /// The single shortcut shared by tap and hold.
    case tingHold
    case tingStart, tingEnd

    static let ofTheTing: [ShortcutSlot] = [.tingHold, .tingStart, .tingEnd]

    var key: Preferences.Key {
        switch self {
        case .popPhoneStart: .popPhoneStart
        case .popPhoneStop: .popPhoneStop
        case .popPhoneHold: .popPhoneHold
        case .popPhoneDown: .popPhoneDown
        case .popPhoneUp: .popPhoneUp
        case .tingHold: .tingHold
        case .tingStart: .tingStart
        case .tingEnd: .tingEnd
        }
    }

    var title: String {
        switch self {
        case .popPhoneStart: "Press to start"
        case .popPhoneStop: "Press to stop"
        case .popPhoneHold, .tingHold: "Hold down"
        case .popPhoneDown: "When you press"
        case .tingStart: "When you squeeze"
        case .popPhoneUp, .tingEnd: "When you let go"
        }
    }
}

/// How the Ting's handle uses its shortcuts.
enum TingShortcutMode: String, CaseIterable, Sendable {
    /// A single press on squeeze, with no second press on release.
    case tap
    /// One is held down for as long as the handle is.
    case hold
    /// One is pressed at the start, one at the end, or both.
    case press
}

/// How the POP Phone's button uses its shortcuts.
enum PopPhoneShortcutMode: String, CaseIterable, Sendable {
    /// One press starts, the next one stops.
    case turns
    /// One is held down for as long as the button is.
    case hold
    /// One is pressed as the button goes down, one as it comes up, or both.
    case press
}
