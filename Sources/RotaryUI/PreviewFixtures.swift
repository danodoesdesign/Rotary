import Foundation
import MenuBarUI
import RotaryCore

/// The menu's main states, as a stub model with no hardware behind it. Shared
/// by the `#Preview`s and by the RenderPreviews tool that screenshots the menu
/// offscreen. Mirrors Latte's `PreviewFixtures`.
public enum PreviewState: String, CaseIterable, Sendable {
    case notConnected = "not-connected"
    case connected
    case pairedTing = "ting-and-remote"
    case pairedPhone = "phone-and-remote"
    case pairedEmpty = "wired-and-bluetooth-empty"
    case wiredOnly = "wired-only"
    case hardwareSettings = "hardware-settings"
    case remoteOnly = "remote-only"
    case noDevices = "no-devices"
    case pairedSettings = "paired-settings"
    case pairedShortcuts = "paired-shortcuts"
    case remoteShortcuts = "remote-shortcuts"
    case remoteSettings = "remote-settings"
    case tingAdapter = "ting-adapter"
    case tingConnected = "ting-connected"
    case fxMicNotConnected = "fx-mic-not-connected"
    case fxMicConnected = "fx-mic-connected"
    case shortcuts
    case phoneHold = "phone-hold"
    case phoneStartAndEnd = "phone-start-and-end"
    case tingShortcuts = "ting-shortcuts"
    case tingStartAndEnd = "ting-start-and-end"
    case settingsExpanded = "settings-expanded"
    case tingSettings = "ting-settings"

    var device: ChosenDevice {
        switch self {
        case .pairedTing, .wiredOnly, .pairedSettings, .pairedShortcuts, .tingAdapter, .tingConnected, .fxMicNotConnected, .fxMicConnected, .tingSettings, .tingShortcuts,
            .tingStartAndEnd: .ting
        default: .popPhone
        }
    }

    var tingColour: TingColour {
        switch self {
        case .fxMicNotConnected, .fxMicConnected, .tingSettings, .tingShortcuts: .fxMic
        default: .ting
        }
    }

    /// Whether the device is connected in this state.
    var isConnected: Bool {
        switch self {
        case .pairedEmpty, .remoteOnly, .remoteSettings, .noDevices, .notConnected, .tingAdapter, .fxMicNotConnected: false
        default: true
        }
    }

    /// What is known about the Ting in this state.
    var tingState: TingState {
        guard device == .ting else { return .noAdapter }
        return isConnected ? .connected : self == .tingAdapter ? .unsure : .noAdapter
    }

    /// Whether the Shortcuts section starts expanded in this state.
    public var shortcutsExpanded: Bool {
        [.shortcuts, .pairedShortcuts, .remoteShortcuts, .phoneHold, .phoneStartAndEnd, .tingShortcuts, .tingStartAndEnd].contains(self)
    }

    /// Whether the Settings section starts expanded in this state.
    public var settingsExpanded: Bool {
        [.hardwareSettings, .settingsExpanded, .tingSettings, .pairedSettings, .remoteSettings].contains(self)
    }
}

/// A login item that is never registered, for previews and the render tool.
private struct PreviewLoginItem: LoginItemManaging {
    var isEnabled: Bool { false }
    func setEnabled(_ isEnabled: Bool) throws {}
}

/// A Ting that is however a preview says it is.
private final class PreviewTing: TingWatching {
    let state: TingState
    let level: Float = 0
    let isPluggedIn = false
    var isListening = false
    var listensForClick = true
    let isSqueezed = false
    let adapterName: String? = nil

    init(_ state: TingState) {
        self.state = state
    }

    func start(onChange: @escaping @MainActor () -> Void) {}
    func stop() {}
    func refresh() {}
}

/// Sound devices that aren't there.
private final class PreviewSound: SoundSelecting {
    private var chosen: [SoundSide: String] = [.input: "mic", .output: "speakers"]

    func devices() -> [AudioDevice] {
        [
            AudioDevice(uid: "mic", name: "MacBook Pro Microphone", model: "", inputChannels: 1, outputChannels: 0),
            AudioDevice(uid: "speakers", name: "MacBook Pro Speakers", model: "", inputChannels: 0, outputChannels: 2),
            AudioDevice(uid: "phone", name: PopPhoneIdentifier.audioDeviceName, model: ""),
            AudioDevice(uid: "ting", name: "USB Audio Device", model: ""),
        ]
    }
    func current(_ side: SoundSide) -> String? { chosen[side] }
    func select(_ identifier: String, for side: SoundSide) -> Bool {
        chosen[side] = identifier
        return true
    }
    func startObserving(_ onChange: @escaping @MainActor () -> Void) {}
    func stopObserving() {}
}

extension RotaryModel {
    /// A model in a given state that never talks to hardware and never reads
    /// the user's real preferences or login item.
    public static func preview(_ state: PreviewState) -> RotaryModel {
        let suite = "\(RotaryAppIdentity.bundleIdentifier).preview"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let pair = [
            PreviewState.hardwareSettings, .pairedTing, .pairedPhone, .pairedEmpty, .wiredOnly, .remoteOnly, .noDevices,
            .pairedSettings, .pairedShortcuts, .remoteShortcuts, .remoteSettings,
        ].contains(state)
        let remote = pair ? RemotePanel(watcher: nil, keys: nil, defaults: defaults) : nil
        remote?.pretend(![.pairedEmpty, .wiredOnly, .hardwareSettings, .noDevices].contains(state))
        if state == .remoteShortcuts { remote?.openShortcuts() }
        let model = RotaryModel(
            remote: remote,
            monitor: nil, defaults: defaults, loginItem: PreviewLoginItem(), systemAudio: nil,
            soundSelection: PreviewSound(), soundSettling: .zero, buttonRule: nil,
            ting: PreviewTing(state.tingState), keys: nil, buttonHold: nil, radio: nil)
        if pair && state != .wiredOnly && state != .hardwareSettings && state != .noDevices { model.setRemoteEnabled(true) }
        if [.remoteOnly, .noDevices, .remoteSettings].contains(state) { model.setWiredEnabled(false) }
        model.setDevice(state.device)
        model.setTingColour(state.tingColour)
        let talk = KeyboardShortcutSpec(keyCode: 17, modifiers: [.control, .option])
        model.setShortcut(talk, for: .tingHold)
        model.setShortcut(talk, for: .tingStart)
        model.setShortcut(KeyboardShortcutSpec(keyCode: 36, modifiers: .command), for: .tingEnd)
        model.setShortcut(talk, for: .popPhoneHold)
        model.setShortcut(talk, for: .popPhoneDown)
        model.setShortcut(KeyboardShortcutSpec(keyCode: 36, modifiers: .command), for: .popPhoneUp)
        if state == .phoneHold { model.setPopPhoneMode(.hold) }
        if state == .phoneStartAndEnd { model.setPopPhoneMode(.press) }
        if state == .tingStartAndEnd { model.setTingMode(.press) }
        model.setConnected(state.device == .popPhone && state.isConnected)
        model.setTingState(state.tingState)
        model.sound?.start()
        if state.isConnected {
            let name = state.device == .popPhone ? PopPhoneIdentifier.audioDeviceName : "USB Audio Device"
            model.sound?.follow(name, sides: Set(model.soundSides), isAutomatic: state.settingsExpanded)
            if state.settingsExpanded {
                model.setPopPhoneTakesSound(true)
                model.setTingTakesInput(true)
                model.setTingRadioClick(true)
            }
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
