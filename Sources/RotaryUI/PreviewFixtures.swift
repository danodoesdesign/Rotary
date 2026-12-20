import Foundation
import MenuBarUI

/// The menu's main states, as a stub model with no hardware behind it. Shared
/// by the `#Preview`s and by the RenderPreviews tool that screenshots the menu
/// offscreen. Mirrors Latte's `PreviewFixtures`.
public enum PreviewState: String, CaseIterable, Sendable {
    case notConnected = "not-connected"
    case connected
    case connectionsExpanded = "connections-expanded"
    case connectionDetail = "connection-detail"
    case settingsCollapsed = "settings-collapsed"
    case settingsExpanded = "settings-expanded"

    /// Whether a POP Phone is attached in this state.
    public var isConnected: Bool {
        switch self {
        case .notConnected:
            false
        case .connected, .connectionsExpanded, .connectionDetail, .settingsCollapsed, .settingsExpanded:
            true
        }
    }

    /// Whether the Connections section starts expanded in this state.
    public var connectionsExpanded: Bool {
        self == .connectionsExpanded || self == .connectionDetail
    }

    /// Whether the Wispr Flow row's "how it works" tray starts open.
    public var connectionDetailExpanded: Bool {
        self == .connectionDetail
    }

    /// Whether the Settings section starts expanded in this state.
    public var settingsExpanded: Bool {
        self == .settingsExpanded
    }
}

/// A login item that is never registered, for previews and the render tool.
private struct PreviewLoginItem: LoginItemManaging {
    var isEnabled: Bool { false }
    func setEnabled(_ isEnabled: Bool) throws {}
}

extension RotaryModel {
    /// A model in a given state that never talks to hardware and never reads
    /// the user's real preferences or login item.
    public static func preview(_ state: PreviewState) -> RotaryModel {
        let suite = "\(RotaryAppIdentity.bundleIdentifier).preview"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let model = RotaryModel(
            monitor: nil, defaults: defaults, loginItem: PreviewLoginItem(), systemAudio: nil, buttonRule: nil)
        model.setConnected(state.isConnected)
        model.setMicSwapStatus(model.enabledConnections.isEmpty ? .off : .ready)
        if state.isConnected {
            // A plausible few seconds of speech: bursts with a soft release.
            model.setPreviewSamples(
                (0..<80).map { index in
                    let t = Double(index) / 6
                    let burst = max(0, sin(t)) * (0.55 + 0.45 * sin(t * 3.7))
                    return Float(burst * burst)
                })
        }
        return model
    }
}
