import BarKitDevices
import Foundation
import OSLog
import Observation
import RotaryCore

/// Remote controls are independent of the wired selector and squeeze listener.
@Observable @MainActor
public final class RemotePanel {
    enum Problem: String {
        case access = "Needs access"
        case control = "Control unavailable"
    }

    private let logger = Logger(subsystem: RotaryAppIdentity.logSubsystem, category: "remote")
    private let micLog = Logger(subsystem: RotaryAppIdentity.logSubsystem, category: "remoteMic")
    private let watcher: (any RemoteWatching)?
    private let keys: (any KeyPressing)?
    private let preferences: Preferences
    let voice: (any VoiceHolding)?
    private(set) var micHold: KeyboardShortcutSpec?
    func assignMicHold(_ shortcut: KeyboardShortcutSpec?) {
        resetPress()
        micHold = shortcut
        preferences.remoteMicHold = shortcut
    }

    private(set) var useRemoteMic = false
    func stopMicrophone() {
        voiceButtonDown = false
        voice?.release()
        if holding == .mic { holding = nil }
    }
    func setSwitchInputWhileHeld(_ enabled: Bool) {
        guard let voice else { return }
        voice.switchInputWhileHeld = enabled
        preferences.set(enabled, for: .remoteSwitchInput)
    }
    private var voiceButtonDown = false
    func setRemoteMic(_ enabled: Bool) {
        guard voice != nil, enabled != useRemoteMic else {return}
        resetPress()
        useRemoteMic = enabled
        preferences.remoteMicHold = micHold
        preferences.remoteMicrophone = enabled
        voice?.publish(started && enabled)
        if started && enabled && physical == .connected { voice?.remoteConnected() }
        updateShortcuts()
    }
    private var started = false
    private var recording = false
    private var ticket = 0
    private var lingering: Task<Void, Never>?
    private var keyInUse = false
    private var held = Set<RemoteButton>()
    private var holding: RemoteButton?
    private(set) var holdButtons: Set<RemoteButton>
    let player: HoldToTalk?
    private var physical = RemoteConnection.disconnected
    private(set) var availableButtons = Set<RemoteButton>()
    private(set) var shortcuts: [RemoteButton: KeyboardShortcutSpec] = [:]
    private(set) var press = DevicePress()
    private(set) var last: RemoteButton?
    private(set) var active = false
    private(set) var problem: Problem?
    package private(set) var isPretending = false
    package var canPretend: Bool { physical == .disconnected }
    var connected: Bool { isPretending || physical == .connected }
    var hasShortcut: Bool { !shortcuts.isEmpty }
    var hasUsableShortcut: Bool { (useRemoteMic && availableButtons.contains(.mic)) || !availableButtons.isDisjoint(with: shortcuts.keys) }
    var onConnection: (() -> Void)?

    // Keep the editor open when the menu is rebuilt
    // or a device disconnects. Nothing about this state enables a shortcut.
    var shortcutsExpanded = false
    var configuringRemote = false

    package init(watcher: (any RemoteWatching)?, keys: (any KeyPressing)?, defaults: UserDefaults, voice: (any VoiceHolding)? = nil) {
        self.voice = voice
        self.watcher = watcher
        self.keys = keys
        player = keys.map { HoldToTalk(keys: $0, mic: nil, pause: .zero) }
        preferences = Preferences(defaults: defaults)
        useRemoteMic = voice != nil && preferences.remoteMicrophone
        micHold = preferences.remoteMicHold
        voice?.switchInputWhileHeld = preferences.bool(.remoteSwitchInput)
        let saved = preferences.remoteShortcuts
        shortcuts = saved
        holdButtons = preferences.remoteHolds.intersection(saved.keys)
    }

    var status: String {
        if isPretending { return "Simulated" }
        if voice?.isStreaming == true { return "Mic on" }
        if physical == .ambiguous { return "Multiple remotes" }
        guard connected else { return "Not connected" }
        if let problem { return problem.rawValue }
        if keyInUse { return "Key already held" }
        return active ? "Shortcuts active" : "Connected"
    }

    func openShortcuts() {
        configuringRemote = true
        shortcutsExpanded = true
    }

    func unavailable(_ button: RemoteButton) -> Bool {
        physical == .connected && !availableButtons.contains(button)
    }

    func start() {
        guard !started else { return }
        started = true
        if useRemoteMic {
            voice?.publish(true)
            (voice as? RemoteVoice)?.refresh()
        }
        watcher?.start { [weak self] connection in
            guard let self, self.started else { return }
            self.releaseButtons()
            self.physical = connection
            self.availableButtons = connection == .connected ? self.watcher?.availableButtons ?? [] : []
            if connection != .disconnected { self.isPretending = false }
            self.updateShortcuts()
            if connection == .connected && self.useRemoteMic { self.voice?.remoteConnected() }
            self.logger.notice(
                "Siri Remote \(String(describing: connection), privacy: .public), controls \(self.availableButtons.count), shortcuts active \(self.active)"
            )
            self.onConnection?()
        }
    }

    func refresh() {
        guard started else { return }
        releaseButtons()
        watcher?.refresh()
    }

    func stop() {
        started = false
        releaseButtons()
        voice?.publish(false)
        watcher?.stop()
        physical = .disconnected
        availableButtons = []
        isPretending = false
    }

    func assign(_ shortcut: KeyboardShortcutSpec?, to button: RemoteButton) {
        // Editing while a button is down must not fire the new action on release.
        resetPress()
        shortcuts[button] = shortcut
        preferences.remoteShortcuts = shortcuts
        if shortcut == nil {
            holdButtons.remove(button)
            preferences.remoteHolds = holdButtons
        }
        updateShortcuts()
    }

    func setHold(_ hold: Bool, for button: RemoteButton) {
        guard shortcuts[button] != nil, holdButtons.contains(button) != hold else { return }
        resetPress()
        if hold { holdButtons.insert(button) } else { holdButtons.remove(button) }
        preferences.remoteHolds = holdButtons
    }

    func setRecording(_ value: Bool) {
        guard recording != value else { return }
        recording = value
        resetPress()
    }

    /// An assignment is the opt-in. Keep the link while it can actually be
    /// used. Never suppress native input for a mapping the device can't send.
    func updateShortcuts() {
        guard started, physical == .connected, !isPretending, hasUsableShortcut, let watcher else {
            releaseButtons()
            return
        }
        guard keys?.isAllowed == true else {
            releaseButtons()
            problem = .access
            return
        }
        guard !active else { return }
        problem = nil
        ticket &+= 1
        let token = ticket
        let opened = watcher.listenExclusively { [weak self] button, down in
            guard let self, self.ticket == token, self.active, self.availableButtons.contains(button) else { return }
            guard self.keys?.isAllowed == true else {
                self.releaseButtons()
                self.problem = .access
                return
            }
            if !self.recording { self.show(button, down: down) }
        }
        guard ticket == token else { return }
        active = opened
        if !opened { problem = .control }
    }

    private func releaseButtons() {
        ticket &+= 1
        let wasActive = active
        active = false
        if wasActive { watcher?.silence() }
        problem = nil
        resetPress()
    }

    private func resetPress() {
        if voiceButtonDown { micLog.notice("button reset before release") }
        voiceButtonDown = false
        voice?.cancel()
        player?.cancel()
        holding = nil
        lingering?.cancel()
        lingering = nil
        keyInUse = false
        held.removeAll()
        press.letGo()
        last = nil
    }

    package func pretend(_ present: Bool) {
        guard canPretend else { return }
        releaseButtons()
        isPretending = present
        onConnection?()
    }

    package func simulate(_ button: RemoteButton) {
        guard isPretending else { return }
        show(button, down: true)
        show(button, down: false)
    }

    private func show(_ button: RemoteButton, down: Bool) {
        if button == .mic, useRemoteMic, active, !isPretending {
            if down { micLog.notice("button down") }
            else { micLog.notice("button up") }
        }
        if down {
            guard held.insert(button).inserted else { return }
            lingering?.cancel()
            keyInUse = false
            last = button
            press.hold()
            if button == .mic, useRemoteMic, active, !isPretending {
                guard holding == nil, keys?.held == nil else {keyInUse=true;return}
                voiceButtonDown = true
                // The voice session owns both edges, including helper failure.
                // Reserve the player while routing, before the key is pressed.
                let action: (@MainActor (Bool) -> Void)?
                if let shortcut = micHold {
                    holding = .mic
                    action = { [weak self] down in
                        guard let self, self.holding == .mic else { return }
                        if down {
                            guard self.voiceButtonDown, self.keys?.held == nil else { return }
                            self.player?.squeeze(.hold(shortcut.chord))
                        } else {
                            self.player?.letGo()
                            self.holding = nil
                        }
                    }
                } else {
                    action = nil
                }
                voice?.press(shortcut: action) { [weak self] in
                    guard let self, self.voiceButtonDown, self.held.contains(.mic) else { return false }
                    return self.watcher?.requestVoice() == true
                }
                if voice?.isStreaming != true {
                    holding = nil
                    voiceButtonDown = false
                }
                return
            }
            if holdButtons.contains(button), active, !isPretending, let shortcut = shortcuts[button] {
                guard holding == nil, keys?.held == nil else {
                    keyInUse = true
                    return
                }
                holding = button
                player?.squeeze(.hold(shortcut.chord))
            }
            return
        }
        guard held.remove(button) != nil else { return }
        if let other = held.first {
            last = other
        } else {
            press.letGo()
            lingering = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(900))
                if !Task.isCancelled {
                    self?.last = nil
                    self?.keyInUse = false
                }
            }
        }
        if button == .mic, useRemoteMic {
            if voiceButtonDown { stopMicrophone() }
            return
        }
        if holding == button {
            holding = nil
            player?.letGo()
            return
        }
        guard active, !isPretending, !holdButtons.contains(button), let shortcut = shortcuts[button] else { return }
        guard holding == nil, keys?.held?.overlaps(shortcut.chord) != true else {
            keyInUse = true
            return
        }
        player?.squeeze(.press(start: shortcut.chord, end: nil))
        player?.letGo()
    }
}
