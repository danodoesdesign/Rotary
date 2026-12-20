import Foundation

/// An app the handset button can drive. The catalogue is fixed in code; the
/// user picks which one is on (at most one at a time).
public enum HandsetConnection: String, CaseIterable, Codable, Sendable, Identifiable {
    case wisprFlow

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .wisprFlow: "Wispr Flow"
        }
    }

    /// Bundle identifiers the app ships under, used to check it is installed
    /// and, where a shortcut only works in the foreground, to bring it forward.
    public var bundleIdentifiers: [String] {
        switch self {
        case .wisprFlow: ["com.electron.wispr-flow"]
        }
    }

    /// What the button starts in this app.
    public var actionName: String {
        switch self {
        case .wisprFlow: "dictation"
        }
    }

    /// Whether the app must be frontmost for its shortcut to land. Flow's
    /// shortcut is global, so no.
    public var needsActivation: Bool {
        false
    }

    /// The SF Symbol drawn for the app.
    public var symbolName: String {
        switch self {
        case .wisprFlow: "waveform"
        }
    }
}
