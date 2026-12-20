import AppKit
import MenuBarUI
import OSLog
import Observation
import RotaryCore

/// The menu's view model: the POP Phone connection state, the persisted
/// settings (menu-bar icon, launch at login, show-only-while-connected, the
/// button shortcut), and the footer actions. Mirrors the shape of Latte's
/// `DisplayControlModel` — a `shared` singleton, dependencies injected with
/// production defaults, and `start()` / `stop()` lifecycle — so button capture,
/// app targeting, and Connections can grow into it without reshaping it.
@Observable
@MainActor
public final class RotaryModel {
    public static let shared = RotaryModel()

    // MARK: Connection state

    /// The POP Phone's connection state, driven by `monitor` (live IOKit USB
    /// detection in production; a fake — or `nil` — in previews and tests).
    public private(set) var state: PopPhoneState {
        didSet {
            // A connection spends the reveal: from here the setting rules again.
            if state.isConnected { isRevealedWhileDisconnected = false }
        }
    }

    /// The item was asked for while no handset is connected, by reopening
    /// the app or by turning the "only while connected" setting on. It stays
    /// until the handset next connects and disconnects.
    public private(set) var isRevealedWhileDisconnected = false

    // MARK: Settings kept here

    /// The symbol drawn in the menu bar, chosen in Settings and persisted.
    private(set) var menuBarSymbol: MenuBarSymbol
    /// When on, the menu-bar item is hidden unless a POP Phone is connected.
    private(set) var showOnlyWhileConnected: Bool
    /// Whether the handset waveform row is shown (and so whether the handset
    /// is listened to while the menu is open).
    private(set) var showWaveform: Bool
    /// Reflects the real `SMAppService` registration; not stored in preferences.
    private(set) var launchAtLoginEnabled: Bool
    // MARK: Connections

    /// The connection the handset button drives — at most one is on at a time,
    /// so switching one on switches the other off. `nil` means the button does
    /// nothing and the mic-swap is off.
    private(set) var activeConnection: HandsetConnection?

    /// The connections switched on: the active one, or none.
    var enabledConnections: Set<HandsetConnection> {
        activeConnection.map { [$0] } ?? []
    }
    /// Each connection's shortcut, written into the button rule when active.
    private var shortcuts: [HandsetConnection: KeyboardShortcutSpec] = [:]
    /// The live status of the mic-swap, mirrored from `micSwap` so the
    /// Connections rows can observe it.
    private(set) var micSwapStatus: WisprFlowMicSwap.Status = .off
    /// Why the Karabiner button rule could not be written, if it couldn't.
    private(set) var buttonRuleError: String?

    static let defaultMenuBarSymbol = "phone.fill"
    /// POP-Phone-ish presets, plus a café nod to Latte/Espresso (`cup.and.saucer.fill`).
    static let presetMenuBarSymbols = [
        "phone.fill", "phone", "teletype", "candybarphone", "cup.and.saucer.fill",
    ]

    // MARK: Collaborators

    /// Detection, injected so a fake can drive the state in tests. Defaults to
    /// the live IOKit USB monitor (`IOKitPopPhoneMonitor`); previews and tests
    /// pass `nil` or a fake so they never touch hardware.
    private let monitor: (any PopPhoneMonitoring)?
    /// The Wispr Flow mic-swap Connection: watches the handset's Core Audio
    /// capture state and restores the previous mic when it goes idle. `nil` in
    /// previews and tests, which never touch Core Audio.
    private let micSwap: WisprFlowMicSwap?
    /// The Karabiner rule that *is* the handset button until Rotary captures
    /// it itself; rewritten when the active connection or its shortcut changes.
    /// `nil` in previews and tests, which must never touch the user's config.
    private let buttonRule: KarabinerButtonRule?
    /// The handset level meter behind the waveform. Only ever runs while the
    /// menu is open (see `startMetering`/`stopMetering`); previews never start it.
    private let meter = HandsetLevelMeter()
    /// `false` when built without Core Audio (previews, tests): metering and the
    /// microphone prompt are then off the table.
    private let isLive: Bool
    /// A fixed waveform for previews and the render tool, in place of the meter.
    private(set) var previewSamples: [Float]?
    private let preferences: Preferences
    private let loginItem: any LoginItemManaging
    private let logger = Logger(subsystem: RotaryAppIdentity.logSubsystem, category: "model")
    private var started = false

    // MARK: Lifecycle

    public init(
        monitor: (any PopPhoneMonitoring)? = IOKitPopPhoneMonitor(),
        defaults: UserDefaults = .standard,
        loginItem: any LoginItemManaging = SMAppServiceLoginItem(),
        systemAudio: (any SystemAudioControlling)? = CoreAudioSystemAudio(),
        buttonRule: KarabinerButtonRule? = KarabinerButtonRule()
    ) {
        self.monitor = monitor
        self.loginItem = loginItem
        self.isLive = systemAudio != nil
        self.state = PopPhoneState()
        let preferences = Preferences(defaults: defaults)
        self.preferences = preferences
        menuBarSymbol =
            preferences.string(.menuBarSymbol).flatMap(MenuBarSymbol.init(encoded:))
            ?? .name(Self.defaultMenuBarSymbol)
        showOnlyWhileConnected = preferences.bool(.showOnlyWhileConnected)
        showWaveform = preferences.bool(.showWaveform, default: true)
        launchAtLoginEnabled = loginItem.isEnabled
        micSwap = systemAudio.map { WisprFlowMicSwap(audio: $0) }
        self.buttonRule = buttonRule

        // Connections: the stored choice; else migrate the earlier multi-switch
        // set, else the original single Wispr Flow switch (on unless turned off).
        if let stored = preferences.string(.activeConnection) {
            activeConnection = HandsetConnection(rawValue: stored)
        } else if let stored = preferences.string(.enabledConnections) {
            let enabled = Set(stored.split(separator: ",").compactMap { HandsetConnection(rawValue: String($0)) })
            activeConnection = HandsetConnection.allCases.first { enabled.contains($0) }
        } else {
            activeConnection = preferences.bool(.wisprFlowEnabled, default: true) ? .wisprFlow : nil
        }
        for connection in HandsetConnection.allCases {
            // The pre-Connections "buttonShortcut" was Wispr Flow's.
            let stored =
                preferences.string(.shortcut(for: connection))
                ?? (connection == .wisprFlow ? preferences.string(.buttonShortcut) : nil)
            shortcuts[connection] =
                stored.flatMap(KeyboardShortcutSpec.init(encoded:)) ?? .defaultShortcut(for: connection)
        }

        micSwap?.onStatusChange = { [weak self] in
            guard let self, let micSwap = self.micSwap else { return }
            self.micSwapStatus = micSwap.status
        }
    }

    public func start() async {
        guard !started else { return }
        started = true
        monitor?.start { [weak self] state in
            Task { @MainActor in self?.apply(state) }
        }
        if !enabledConnections.isEmpty { micSwap?.setEnabled(true) }
        syncButtonRule()
    }

    public func stop() {
        monitor?.stop()
        micSwap?.setEnabled(false)
        started = false
    }

    func quit() {
        NSApplication.shared.terminate(nil)
    }

    /// Called when the user ⌘-drags the item out of the menu bar. A menu-bar-only
    /// app has no other window, so it quits like the system extras do.
    public func menuBarItemWasRemoved() {
        logger.notice("Menu bar item removed by the user; quitting")
        quit()
    }

    /// Re-reads the current connection state (the footer's Refresh calls it).
    func refresh() {
        monitor?.refresh()
    }

    // MARK: Derived state, read by the views

    public var isConnected: Bool {
        state.isConnected
    }

    /// The device name shown in the top row.
    var deviceName: String {
        "POP Phone"
    }

    /// The handset's full product name, revealed by clicking the name — the
    /// same name it has as an audio device.
    var deviceTechnicalName: String {
        PopPhoneIdentifier.audioDeviceName
    }

    public var statusText: String {
        state.statusText
    }

    /// The symbol drawn in the menu bar: the user's chosen icon.
    public var statusSymbol: MenuBarSymbol {
        menuBarSymbol
    }

    /// Whether the menu-bar item is shown at all, honouring the
    /// "only while connected" preference and a reveal while disconnected.
    /// Drives `MenuBarExtra`'s `isInserted`.
    public var isMenuBarItemVisible: Bool {
        !showOnlyWhileConnected || isConnected || isRevealedWhileDisconnected
    }

    /// The way back when the item is hidden: opening Rotary while it is
    /// already running (Finder, Spotlight, Launchpad, `open -a Rotary`) shows
    /// the item until the handset next disconnects.
    public func revealMenuBarItem() {
        guard !isConnected, showOnlyWhileConnected else { return }
        logger.notice("Reopened while hidden; showing the menu bar item until the next disconnect")
        isRevealedWhileDisconnected = true
    }

    // MARK: Settings

    /// Accepts an SF Symbol name or a symbol glyph pasted from the SF Symbols
    /// app; returns `false` when the input is neither.
    @discardableResult
    func setMenuBarSymbol(from input: String) -> Bool {
        guard let symbol = MenuBarSymbol(userInput: input) else { return false }
        menuBarSymbol = symbol
        preferences.set(symbol.encoded, for: .menuBarSymbol)
        return true
    }

    func setShowOnlyWhileConnected(_ isEnabled: Bool) {
        showOnlyWhileConnected = isEnabled
        preferences.set(isEnabled, for: .showOnlyWhileConnected)
        // Turned on while disconnected, the item must not vanish under the
        // pointer: keep it until the handset next connects and disconnects.
        isRevealedWhileDisconnected = isEnabled && !isConnected
    }

    /// Shows or hides the waveform row. Hiding it also stops listening to the
    /// handset, since the row's disappearance stops the meter.
    func setShowWaveform(_ isEnabled: Bool) {
        showWaveform = isEnabled
        preferences.set(isEnabled, for: .showWaveform)
    }

    /// Registers or unregisters the login item, then reflects the real
    /// `SMAppService` status so a failed registration cannot leave the switch
    /// showing On.
    func setLaunchAtLoginEnabled(_ isEnabled: Bool) {
        do {
            try loginItem.setEnabled(isEnabled)
        } catch {
            logger.error("Login item change failed: \(error.localizedDescription, privacy: .public)")
        }
        launchAtLoginEnabled = loginItem.isEnabled
    }

    // MARK: Connections

    func isConnectionEnabled(_ connection: HandsetConnection) -> Bool {
        enabledConnections.contains(connection)
    }

    /// Whether the app is on this Mac. Always true without Core Audio behind
    /// us (previews and tests), so the rows render enabled there.
    func isConnectionInstalled(_ connection: HandsetConnection) -> Bool {
        guard isLive else { return true }
        return connection.bundleIdentifiers.contains {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
        }
    }

    /// Switches a connection on or off. Only one can be on: switching one on
    /// switches the other off. The mic-swap runs while one is on.
    func setConnection(_ connection: HandsetConnection, enabled: Bool) {
        if enabled {
            activeConnection = connection
        } else if activeConnection == connection {
            activeConnection = nil
        }
        persistConnections()
        if let micSwap {
            micSwap.setEnabled(activeConnection != nil)
        } else {
            micSwapStatus = activeConnection == nil ? .off : .ready
        }
        syncButtonRule()
    }

    func shortcut(for connection: HandsetConnection) -> KeyboardShortcutSpec {
        shortcuts[connection] ?? .defaultShortcut(for: connection)
    }

    func setShortcut(_ shortcut: KeyboardShortcutSpec, for connection: HandsetConnection) {
        shortcuts[connection] = shortcut
        preferences.set(shortcut.encoded, for: .shortcut(for: connection))
        if connection == activeConnection { syncButtonRule() }
    }

    /// The one-line status under a connection's name.
    func connectionStatusText(_ connection: HandsetConnection) -> String {
        guard isConnectionInstalled(connection) else { return "\(connection.title) isn't installed" }
        guard activeConnection == connection else { return "Off" }
        return micSwapStatus == .active
            ? "Handset is the mic"
            : "Button starts \(connection.actionName) on the handset"
    }

    private func persistConnections() {
        preferences.set(activeConnection?.rawValue ?? "", for: .activeConnection)
    }

    /// The mic-switch script the button rule runs first, as a shell command:
    /// forward-only, makes the handset the default input before the app opens
    /// the mic. Rotary installs it itself (see `MicSwitchScript`).
    static var micSwitchShellCommand: String {
        MicSwitchScript.shellCommand
    }

    /// Rewrites the Karabiner rule so the button drives the active connection
    /// with its shortcut — or does nothing when every connection is off.
    private func syncButtonRule() {
        guard isLive, let buttonRule, buttonRule.isAvailable else { return }
        do {
            try MicSwitchScript.install()
        } catch {
            buttonRuleError = "Couldn't install the mic-switch script"
            logger.error("mic-switch script install failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard MicSwitchScript.canRun() else {
            buttonRuleError = "The mic-switch script can't be run by Karabiner"
            logger.error(
                "mic-switch script is not runnable via /bin/sh: \(Self.micSwitchShellCommand, privacy: .public)")
            return
        }
        var events: [KarabinerEvent] = []
        let description: String
        if let active = activeConnection {
            let shortcut = shortcut(for: active)
            guard let key = shortcut.karabinerEvent else {
                buttonRuleError = "Rotary can't send \(shortcut.displayString) through Karabiner"
                return
            }
            events = [.shell(Self.micSwitchShellCommand), .wait(milliseconds: 250)]
            if active.needsActivation {
                events += [.shell("open -b \(active.bundleIdentifiers[0])"), .wait(milliseconds: 400)]
            }
            events.append(key)
            description = "swap mic to the handset, then \(active.title) (\(shortcut.displayString))"
        } else {
            description = "no connection is on, so the button does nothing"
        }
        do {
            try buttonRule.write(events: events, description: description)
            buttonRuleError = nil
        } catch {
            buttonRuleError = "Couldn't update the Karabiner rule"
            logger.error("button rule write failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Handset level (the waveform)

    /// The handset's current input level, 0…1. Polled by the waveform at
    /// display rate while the menu is open.
    public var handsetLevel: Float {
        meter.currentLevel
    }

    public var meterState: HandsetLevelMeter.State {
        meter.state
    }

    /// Opens the handset for metering. Called when the waveform appears (the
    /// menu opened). Our own capture is invisible to the mic-swap, which only
    /// watches Flow's processes.
    func startMetering() {
        guard isLive, isConnected else { return }
        Task {
            await meter.start(deviceNamed: PopPhoneIdentifier.audioDeviceName)
            if case .unavailable(let reason) = meter.state {
                logger.notice("meter unavailable: \(reason, privacy: .public)")
            }
        }
    }

    /// Closes the handset again. Called when the waveform disappears (the menu
    /// closed), so nothing keeps the mic open in the background.
    func stopMetering() {
        guard isLive else { return }
        meter.stop()
    }

    /// Fixes the waveform for previews and the render tool.
    func setPreviewSamples(_ samples: [Float]?) {
        previewSamples = samples
    }

    // MARK: Internal

    private func apply(_ state: PopPhoneState) {
        self.state = state
    }

    /// Overrides the connection state for previews and tests, standing in for
    /// the detection that is not wired up yet.
    func setConnected(_ isConnected: Bool) {
        state.connection = isConnected ? .connected : .disconnected
    }

    /// Sets the mic-swap status for previews and the render tool, standing in
    /// for the live Core Audio controller (`micSwap` is `nil` there).
    func setMicSwapStatus(_ status: WisprFlowMicSwap.Status) {
        micSwapStatus = status
    }
}
