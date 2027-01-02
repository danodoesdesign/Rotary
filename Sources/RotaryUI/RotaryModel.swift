import AppKit
import enum BarKit.DeviceShelfState
import BarKitDevices
import MenuBarUI
import OSLog
import Observation
import RotaryCore
import SwiftUI

/// The menu's view model: the chosen device and its state, the persisted
/// settings (the device, menu-bar icon, launch at login,
/// show-only-while-connected, the shortcuts), and the footer actions. Mirrors the shape of Latte's
/// `DisplayControlModel` — a `shared` singleton, dependencies injected with
/// production defaults, and `start()` / `stop()` lifecycle — so new
/// parts can grow into it without reshaping it.
@Observable
@MainActor
public final class RotaryModel {
    public static let shared = application(defaults: .standard)

    /// Only the running app creates a hardware watcher. Both devices share
    /// the key presser so a remote tap can respect keys held by the Ting.
    static func application(defaults: UserDefaults) -> RotaryModel {
        let keys = KeyPresser()
        let remote = RemotePanel(watcher: SiriRemoteWatcher(), keys: keys, defaults: defaults,
                                 voice: RemoteVoice.packaged ? RemoteVoice() : nil)
        return RotaryModel(remote: remote, defaults: defaults, keys: keys)
    }

    // MARK: The device

    /// The remote is independent of the selected wired device.
    package let remote: RemotePanel?

    /// The wired device Rotary uses and shows: whichever was plugged in last, or
    /// was chosen in Settings since.
    public private(set) var device: ChosenDevice
    /// Which of the two the Ting is. Only Rotary's owner can tell.
    private(set) var tingColour: TingColour

    /// Wired listening can be suspended while Bluetooth stays available.
    package private(set) var phoneEnabled: Bool
    package private(set) var tingEnabled: Bool
    package private(set) var remoteEnabled: Bool
    package var wiredEnabled: Bool { phoneEnabled || tingEnabled }
    func detects(_ device: ChosenDevice) -> Bool { device == .popPhone ? phoneEnabled : tingEnabled }
    private var phoneSession = 0
    private var tingSession = 0
    private var wiredRunning: Bool { started && wiredEnabled }

    var shelf: DeviceShelfState {
        DeviceShelfState(primary: wiredEnabled, secondary: remote?.connected == true)
    }

    var editingRemote: Bool { shelf.editsSecondary(preferred: remote?.configuringRemote == true) }

    var shortcutSummary: String? {
        if wiredEnabled, needsPermission { return "Needs access" }
        if let remote, remote.connected {
            if let problem = remote.problem { return problem.rawValue }
            if remote.hasUsableShortcut || (remote.isPretending && remote.hasShortcut) { return nil }
            if remote.hasShortcut && (!wiredEnabled || !hasShortcut) { return "Unavailable" }
        }
        return wiredEnabled ? shortcutsProblem : nil
    }

    // MARK: Connection state

    /// The POP Phone's connection state, driven by `monitor` (live IOKit USB
    /// detection in production; a fake — or `nil` — in previews and tests).
    public private(set) var state: PopPhoneState {
        didSet { spendReveal() }
    }

    /// The item was asked for while no device is connected, by reopening
    /// the app or by turning the "only while connected" setting on. It stays
    /// until the device next connects and disconnects.
    public private(set) var isRevealedWhileDisconnected = false

    /// What is known about the Ting, driven by `ting`.
    public private(set) var tingState: TingState = .noAdapter {
        didSet { spendReveal() }
    }

    // MARK: Presses

    /// What the device's button or handle was last heard to do. The shortcuts
    /// go by the same thing.
    public private(set) var press = DevicePress()
    /// Whether the menu says so: while it lasts, and for a moment after.
    private(set) var isPressShown = false
    private var hidingPress: Task<Void, Never>?
    /// The handle has only just moved: what goes with the radio's click.
    public private(set) var isCueShown = false
    private var hidingCue: Task<Void, Never>?
    private static let cueLasts: Duration = .milliseconds(250)
    /// How long it goes on saying so.
    private let pressLingers: Duration

    // MARK: Settings kept here

    /// The symbol drawn in the menu bar, chosen in Settings and persisted.
    private(set) var menuBarSymbol: MenuBarSymbol
    /// When on, the menu-bar item is hidden unless the device is connected.
    private(set) var showOnlyWhileConnected: Bool
    /// Whether the waveform row is shown (and so whether the POP Phone is
    /// listened to while the menu is open).
    private(set) var showWaveform: Bool
    /// Reflects the real `SMAppService` registration; not stored in preferences.
    private(set) var launchAtLoginEnabled: Bool
    // MARK: Sound

    /// Moves the Mac's sound to the device and back. `nil` in some previews.
    let sound: SoundSwitch?
    /// Whether the Mac's sound moves to the POP Phone for as long as it is
    /// plugged in and chosen.
    private(set) var popPhoneTakesSound: Bool
    /// Whether the Ting is the Mac's microphone for as long as it is detected.
    private(set) var tingTakesInput: Bool

    /// Whether there is a radio click, and something to see, when the Ting is
    /// squeezed and let go.
    private(set) var tingRadioClick: Bool
    /// Which radio that is.
    private(set) var tingRadioSound: RadioSound
    /// Plays it. `nil` in previews.
    private let radio: (any RadioPlaying)?

    // MARK: Shortcuts

    /// What each device presses, and when. Nothing for one that isn't set.
    private var shortcuts: [ShortcutSlot: KeyboardShortcutSpec]
    /// Whether the POP Phone's presses take turns, or it matters how long the
    /// button is held.
    private(set) var popPhoneMode: PopPhoneShortcutMode
    /// Whether the Ting holds a shortcut down, or presses one at each end.
    private(set) var tingMode: TingShortcutMode
    /// Whether a squeeze lasts until the handle is heard being let go, and not
    /// only until the next pause.
    private(set) var tingListensForClick: Bool
    /// Whether macOS lets Rotary press keys, as anything held needs.
    private(set) var canPressKeys: Bool
    /// Whether the user has been sent to System Settings to allow it.
    private(set) var hasAskedForPermission = false
    /// The user is pressing keys to record them, so Rotary shouldn't.
    var isRecordingShortcut = false {
        didSet {
            remote?.setRecording(isRecordingShortcut)
            if isRecordingShortcut { cancelKeys() }
        }
    }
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
    /// Finds the Ting by its adapter and the sound on it. `nil` in previews.
    private let ting: (any TingWatching)?
    /// Puts the previous mic back when an app stops recording from the POP
    /// Phone. `nil` in previews and tests, which never touch Core Audio.
    private let micSwap: MicSwap?
    /// Makes the Ting the mic while it is squeezed, and puts the previous one
    /// back.
    private let tingMicSwap: MicSwap?
    /// Presses the Ting's keys. `nil` in previews.
    private let keys: (any KeyPressing)?
    private let handle: HoldToTalk?
    /// The same for the POP Phone's button. It leaves the Mac's microphone
    /// alone, for the phone mutes its own while the button is held.
    private let heldButton: HoldToTalk?
    private var isSqueezed = false
    private var isFollowingButton = false
    private var sleepObserver: (any NSObjectProtocol)?
    private var wakeObserver: (any NSObjectProtocol)?
    private var accessObserver: (any NSObjectProtocol)?
    /// Looks out for the permission while the user is off allowing it.
    private(set) var awaitingPermission: Task<Void, Never>?
    private let permissionPause: Duration
    /// The Karabiner rule that *is* the handset button until Rotary captures
    /// it itself; rewritten when its shortcut changes. `nil` in previews and
    /// tests, which must never touch the user's config.
    private let buttonRule: KarabinerButtonRule?
    /// Hears the POP Phone's button. `nil` in previews.
    private let button: (any ButtonListening)?
    /// Knows how long it is held. `nil` in previews.
    private let buttonHold: (any ButtonHolding)?
    private let micScript: MicSwitchScript
    /// The handset level meter behind the waveform. Only ever runs while the
    /// menu is open (see `startMetering`/`stopMetering`); previews never start it.
    private let meter = HandsetLevelMeter()
    /// Opens the meter; cancelled when the menu closes before it got going.
    private var metering: Task<Void, Never>?
    /// `false` when built without Core Audio (previews, tests): metering and the
    /// microphone prompt are then off the table.
    private let isLive: Bool
    /// A fixed waveform for previews and the render tool, in place of the meter.
    private(set) var previewSamples: [Float]?
    private let preferences: Preferences
    private let loginItem: any LoginItemManaging
    var supportsLaunchAtLogin: Bool { loginItem is SMAppServiceLoginItem }
    private let logger = Logger(subsystem: RotaryAppIdentity.logSubsystem, category: "model")
    private var started = false
    /// Whether each device is plugged in, once that is known.
    private var pluggedIn: [ChosenDevice: Bool] = [:]
    /// What has been plugged in and not been acted on.
    private var arrived: Set<ChosenDevice> = []
    /// A dock, or a Mac waking up, brings and takes several devices in a row.
    private let settling: Duration
    private(set) var following: Task<Void, Never>?
    /// How many waveforms are on screen.
    private var waveforms = 0

    // MARK: Lifecycle

    public init(
        remote: RemotePanel? = nil,
        monitor: (any PopPhoneMonitoring)? = IOKitPopPhoneMonitor(),
        defaults: UserDefaults = .standard,
        loginItem: any LoginItemManaging = SMAppServiceLoginItem(),
        systemAudio: (any SystemAudioControlling)? = CoreAudioSystemAudio(),
        soundSelection: (any SoundSelecting)? = nil,
        soundSettling: Duration = .milliseconds(400),
        buttonRule: KarabinerButtonRule? = KarabinerButtonRule(),
        micScript: MicSwitchScript = MicSwitchScript(),
        ting: (any TingWatching)? = TingWatcher(),
        keys: (any KeyPressing)? = KeyPresser(),
        button: (any ButtonListening)? = nil,
        buttonHold: (any ButtonHolding)? = ButtonHoldWatcher(),
        radio: (any RadioPlaying)? = RadioSpeaker(),
        settling: Duration = .seconds(1),
        pressLingers: Duration = .milliseconds(900),
        permissionPause: Duration = .seconds(1)
    ) {
        self.remote = remote
        self.monitor = monitor
        self.ting = ting
        self.loginItem = loginItem
        self.isLive = systemAudio != nil
        self.state = PopPhoneState()
        let preferences = Preferences(defaults: defaults)
        self.preferences = preferences
        let wired = preferences.bool(.wiredEnabled, default: true)
        let phone = remote == nil || preferences.bool(.detectPhone, default: wired)
        let tingOn = remote == nil || preferences.bool(.detectTing, default: wired)
        phoneEnabled = phone
        tingEnabled = tingOn
        // Preserve explicit setups from builds that had no discovery switch.
        let configured = !wired || preferences.remoteMicrophone || !preferences.remoteShortcuts.isEmpty
        remoteEnabled = remote != nil && preferences.bool(.detectRemote, default: configured)
        let selected = preferences.string(.device).flatMap(ChosenDevice.init) ?? .popPhone
        device = phone == tingOn ? selected : (phone ? .popPhone : .ting)
        tingColour = preferences.string(.tingColour).flatMap(TingColour.init) ?? .ting
        menuBarSymbol =
            preferences.string(.menuBarSymbol).flatMap(MenuBarSymbol.init(encoded:))
            ?? .name(Self.defaultMenuBarSymbol)
        showOnlyWhileConnected = preferences.bool(.showOnlyWhileConnected)
        showWaveform = preferences.bool(.showWaveform, default: true)
        launchAtLoginEnabled = loginItem.isEnabled
        // Only a model with the Mac's real sound may move it.
        let isReal = systemAudio is CoreAudioSystemAudio
        let sound = (soundSelection ?? (isReal ? CoreAudioSoundSelection() : nil)).map {
            SoundSwitch($0, memory: preferences.soundMemory, settling: soundSettling) { preferences.soundMemory = $0 }
        }
        self.sound = sound
        popPhoneTakesSound = preferences.bool(.popPhoneTakesSound)
        tingTakesInput = preferences.bool(.tingTakesInput)
        tingRadioClick = preferences.bool(.tingRadioClick)
        tingRadioSound = preferences.string(.tingRadioSound).flatMap(RadioSound.init) ?? .handheld
        self.radio = radio
        micSwap = systemAudio.map { MicSwap(audio: $0) }
        let tingMicSwap = systemAudio.map { audio in
            MicSwap(audio: audio, deviceName: { ting?.adapterName }, armsItself: false)
        }
        self.tingMicSwap = tingMicSwap
        for swap in [micSwap, tingMicSwap] { swap?.isKept = { sound?.isHolding(.input) ?? false } }
        self.keys = keys
        handle = keys.map { HoldToTalk(keys: $0, mic: tingMicSwap) }
        if isReal {
            let hex = HexDictation()
            handle?.hex = hex
            handle?.canUseHex = { ting?.adapterName != nil }
            remote?.player?.hex = hex
        }
        heldButton = keys.map { HoldToTalk(keys: $0, mic: nil, pause: .zero) }
        self.buttonHold = buttonHold
        canPressKeys = keys?.isAllowed ?? true
        self.buttonRule = buttonRule
        self.micScript = micScript
        // Unless told otherwise, it hears what the rule has to say.
        self.button = button ?? buttonRule.map { ButtonListener($0) }
        self.settling = settling
        self.pressLingers = pressLingers
        self.permissionPause = permissionPause

        preferences.migrateShortcuts()
        shortcuts = ShortcutSlot.allCases.reduce(into: [:]) { $0[$1] = preferences.shortcut($1) }
        popPhoneMode = preferences.string(.popPhoneMode).flatMap(PopPhoneShortcutMode.init) ?? .turns
        tingMode = preferences.string(.tingMode).flatMap(TingShortcutMode.init) ?? .hold
        tingListensForClick = preferences.bool(.tingListensForClick, default: true)
        ting?.listensForClick = tingListensForClick
        remote?.onConnection = { [weak self] in self?.spendReveal() }
        // However it ended, the next press of the button is a start.
        micSwap?.onRecordingEnded = { buttonRule?.startOver() }
    }

    public func start() async {
        guard !started else { return }
        started = true
        // Nothing can be heard being let go while the Mac sleeps.
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.remote?.stop(); self?.cancelKeys() }
        }
        if remote != nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.started, self.remoteEnabled else { return }
                    self.remote?.start()
                }
            }
        }
        // Sent when any app is allowed or no longer is, a moment too early.
        accessObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self?.checkPermission()
            }
        }
        if remoteEnabled { remote?.start() }
        if wiredEnabled { startWired() }
    }

    private func startWired() {
        sound?.start()
        startUsing()
        if phoneEnabled { watchPhone() }
        if tingEnabled { watchTing() }
    }

    private func watchTing() {
        tingSession &+= 1
        let session = tingSession
        ting?.start { [weak self] in
            guard let self, self.tingSession == session, self.tingEnabled else { return }
            self.readTing()
        }
    }

    private func watchPhone() {
        phoneSession &+= 1
        let session = phoneSession
        monitor?.start { [weak self] state in
            Task { @MainActor in
                guard let self, self.phoneSession == session, self.phoneEnabled else { return }
                self.apply(state)
            }
        }
        button?.start(
            onPress: { [weak self] in
                guard let self, self.phoneSession == session, self.phoneEnabled else { return }
                self.buttonPressed()
            },
            onLetGo: { [weak self] in
                guard let self, self.phoneSession == session, self.phoneEnabled else { return }
                self.buttonLetGoSignalled()
            })
    }

    public func stop() {
        guard started else { return }
        started = false
        sleepObserver.map(NSWorkspace.shared.notificationCenter.removeObserver)
        sleepObserver = nil
        wakeObserver.map(NSWorkspace.shared.notificationCenter.removeObserver)
        wakeObserver = nil
        accessObserver.map(DistributedNotificationCenter.default().removeObserver)
        accessObserver = nil
        awaitingPermission?.cancel()
        remote?.stop()
        if wiredEnabled { stopWired() }
        // Finish all pending key releases before quitting.
        handle?.hex?.finish()
        keys?.finish()
        if isLive { SoundSystem.shared.finish() }
    }

    private func stopWired() {
        phoneSession &+= 1
        tingSession &+= 1
        following?.cancel()
        following = nil
        stopUsing()
        sound?.stop()
        monitor?.stop()
        ting?.stop()
        button?.stop()
        (state, tingState) = (PopPhoneState(), .noAdapter)
        (pluggedIn, arrived) = ([:], [])
        if buttonRule?.isTemporary == true { removeButtonRule() }
        press = DevicePress()
    }

    /// Listens to the chosen device, and only to that one.
    private func startUsing() {
        ting?.isListening = device == .ting
        switch device {
        case .popPhone:
            syncButton()
        case .ting:
            // Without Rotary minding the phone, its button would leave the
            // Mac on the wrong microphone.
            removeButtonRule()
            tingMicSwap?.setEnabled(hasShortcut)
            readTing()
        }
        syncSound()
        syncRadio()
    }

    private func stopUsing() {
        switch device {
        case .popPhone:
            stopMetering()
            micSwap?.setEnabled(false)
            stopFollowingButton()
        case .ting:
            cancelKeys()
            isSqueezed = false
            press.letGo()
            ting?.isListening = false
            tingMicSwap?.setEnabled(false)
            tingState = .noAdapter
            radio?.isReady = false
        }
        hidingPress?.cancel()
        isPressShown = false
        hidingCue?.cancel()
        isCueShown = false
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
        if remoteEnabled { remote?.refresh() }
        if phoneEnabled { monitor?.refresh() }
        if tingEnabled { ting?.refresh() }
    }

    // MARK: Derived state, read by the views

    /// Whether the chosen device is connected.
    public var isConnected: Bool {
        guard wiredEnabled else { return false }
        return switch device {
        case .popPhone: state.isConnected
        case .ting: tingState.isConnected
        }
    }

    /// The device name shown in the top row.
    var deviceName: String {
        device == .popPhone ? device.name : tingColour.name
    }

    /// The device's full product name, revealed by clicking the name.
    var deviceTechnicalName: String {
        device == .popPhone ? PopPhoneIdentifier.audioDeviceName : tingColour.technicalName
    }

    public var statusText: String {
        device == .popPhone ? state.statusText : tingState.statusText
    }

    /// The symbol drawn in the menu bar: the user's chosen icon.
    public var statusSymbol: MenuBarSymbol {
        menuBarSymbol
    }

    private var eitherConnected: Bool { isConnected || remote?.connected == true }

    /// Whether the menu-bar item is shown at all, honouring the
    /// "only while connected" preference and a reveal while disconnected.
    /// Drives `MenuBarExtra`'s `isInserted`.
    public var isMenuBarItemVisible: Bool {
        (!wiredEnabled && !remoteEnabled) || !showOnlyWhileConnected || eitherConnected || isRevealedWhileDisconnected
    }

    /// The way back when the item is hidden: opening Rotary while it is
    /// already running (Finder, Spotlight, Launchpad, `open -a Rotary`) shows
    /// the item until the device next disconnects.
    public func revealMenuBarItem() {
        guard !eitherConnected, showOnlyWhileConnected else { return }
        logger.notice("Reopened while hidden; showing the menu bar item until the next disconnect")
        isRevealedWhileDisconnected = true
    }

    private func spendReveal() {
        // A connection spends the reveal: from here the setting rules again.
        if eitherConnected { isRevealedWhileDisconnected = false }
    }

    // MARK: Settings

    package func setRemoteEnabled(_ enabled: Bool) {
        guard let remote, remoteEnabled != enabled else { return }
        remoteEnabled = enabled
        preferences.set(enabled, for: .detectRemote)
        if !enabled { remote.stop() }
        else if started { remote.start() }
        keepSettingsVisible()
    }

    package func setWiredEnabled(_ enabled: Bool) {
        setWired(phone: enabled, ting: enabled)
    }

    func setDetection(_ device: ChosenDevice, enabled: Bool) {
        setWired(phone: device == .popPhone ? enabled : phoneEnabled,
                 ting: device == .ting ? enabled : tingEnabled)
    }

    private func setWired(phone: Bool, ting: Bool) {
        guard remote != nil, phone != phoneEnabled || ting != tingEnabled else { return }
        let wasRunning = wiredRunning
        let keepsCurrent = device == .popPhone ? phone : ting
        let changedPhone = phone != phoneEnabled
        let changedTing = ting != tingEnabled
        if wasRunning && !keepsCurrent { stopWired() }
        phoneEnabled = phone
        tingEnabled = ting
        preferences.set(phone, for: .detectPhone)
        preferences.set(ting, for: .detectTing)
        // Pin discovery before updating the old master switch used for migration.
        preferences.set(remoteEnabled, for: .detectRemote)
        preferences.set(wiredEnabled, for: .wiredEnabled)
        if !phone && changedPhone { removeButtonRule() }
        if wiredEnabled && !keepsCurrent {
            device = phone ? .popPhone : .ting
            preferences.set(device.rawValue, for: .device)
        }
        if wiredRunning {
            if !wasRunning || !keepsCurrent { startWired() }
            // Changing an inactive detector must not interrupt a live hold.
            else if changedPhone {
                if phone { watchPhone() }
                else { monitor?.stop(); button?.stop(); state = PopPhoneState() }
            } else if changedTing {
                if ting { watchTing() }
                else { self.ting?.stop(); tingState = .noAdapter }
            }
        }
        if !phone { pluggedIn[.popPhone] = nil; arrived.remove(.popPhone) }
        if !ting { pluggedIn[.ting] = nil; arrived.remove(.ting) }
        keepSettingsVisible()
    }

    private func keepSettingsVisible() {
        if showOnlyWhileConnected && !eitherConnected { isRevealedWhileDisconnected = true }
    }

    /// Uses this device, until another is plugged in.
    func setDevice(_ device: ChosenDevice) {
        following?.cancel()
        arrived = []
        guard detects(device), device != self.device else { return }
        use(device)
        // The menu bar item must not vanish while it is being used.
        isRevealedWhileDisconnected = showOnlyWhileConnected && !eitherConnected
    }

    private func use(_ device: ChosenDevice) {
        if wiredRunning { stopUsing() }
        self.device = device
        preferences.set(device.rawValue, for: .device)
        if wiredRunning { startUsing() }
        updateMetering()
    }

    // MARK: Sound

    /// What the Mac can use the chosen device for.
    var soundSides: [SoundSide] {
        device == .popPhone ? [.input, .output] : [.input]
    }

    func setPopPhoneTakesSound(_ isEnabled: Bool) {
        popPhoneTakesSound = isEnabled
        preferences.set(isEnabled, for: .popPhoneTakesSound)
        syncSound()
    }

    func setTingTakesInput(_ isEnabled: Bool) {
        tingTakesInput = isEnabled
        preferences.set(isEnabled, for: .tingTakesInput)
        syncSound()
    }

    private func syncSound() {
        guard wiredRunning else { return }
        // A shortcut borrows the input via MicSwap until the recorder closes.
        // Never let a second, connection-based switch pin that same input.
        let automatic = device == .popPhone ? popPhoneTakesSound : tingTakesInput && !hasShortcut && isSqueezed
        sound?.follow(
            device == .popPhone ? PopPhoneIdentifier.audioDeviceName : ting?.adapterName, sides: Set(soundSides),
            isAutomatic: isConnected && automatic)
    }

    func setTingRadioClick(_ isEnabled: Bool) {
        tingRadioClick = isEnabled
        preferences.set(isEnabled, for: .tingRadioClick)
        syncRadio()
        // What it is that was turned on.
        if isEnabled { hear(.squeeze, as: tingRadioSound) }
    }

    func setTingRadioSound(_ sound: RadioSound) {
        tingRadioSound = sound
        preferences.set(sound.rawValue, for: .tingRadioSound)
    }

    /// Plays one, only to hear what it is like.
    func hear(_ click: RadioClick, as sound: RadioSound) {
        radio?.play(click, as: sound)
    }

    /// Ready to click for as long as there is a handle to squeeze.
    private func syncRadio() {
        radio?.isReady = wiredRunning && tingRadioClick && device == .ting && tingState.isConnected
    }

    func setTingColour(_ colour: TingColour) {
        tingColour = colour
        preferences.set(colour.rawValue, for: .tingColour)
    }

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
        // pointer: keep it until the device next connects and disconnects.
        isRevealedWhileDisconnected = isEnabled && !eitherConnected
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

    // MARK: The chosen device's shortcuts

    /// The moments that can have a shortcut now.
    var slots: [ShortcutSlot] {
        switch device {
        case .popPhone:
            switch popPhoneMode {
            case .turns: [.popPhoneStart, .popPhoneStop]
            case .hold: [.popPhoneHold]
            case .press: [.popPhoneDown, .popPhoneUp]
            }
        case .ting:
            switch tingMode {
            case .tap, .hold: [.tingHold]
            case .press: [.tingStart, .tingEnd]
            }
        }
    }

    /// Whether the device presses anything.
    var hasShortcut: Bool {
        slots.contains { shortcuts[$0] != nil }
    }

    /// Whether Rotary presses the keys itself, which macOS has to allow. For
    /// presses that take turns, Karabiner does.
    var pressesKeysItself: Bool {
        device == .ting || popPhoneMode != .turns
    }

    /// Whether there are shortcuts that macOS won't let Rotary press yet.
    var needsPermission: Bool {
        pressesKeysItself && hasShortcut && !canPressKeys
    }

    /// Why the shortcuts do nothing, if they don't.
    var shortcutsProblem: String? {
        if !hasShortcut { return "None" }
        return needsPermission ? "Needs access" : nil
    }

    /// `nil` if there is none.
    func shortcut(_ slot: ShortcutSlot) -> KeyboardShortcutSpec? {
        shortcuts[slot]
    }

    func setShortcut(_ shortcut: KeyboardShortcutSpec?, for slot: ShortcutSlot) {
        cancelKeys()
        shortcuts[slot] = shortcut
        preferences.set(shortcut, for: slot)
        shortcutsChanged()
    }

    func setPopPhoneMode(_ mode: PopPhoneShortcutMode) {
        cancelKeys()
        popPhoneMode = mode
        preferences.set(mode.rawValue, for: .popPhoneMode)
        shortcutsChanged()
    }

    func setTingMode(_ mode: TingShortcutMode) {
        cancelKeys()
        tingMode = mode
        preferences.set(mode.rawValue, for: .tingMode)
        shortcutsChanged()
    }

    private func shortcutsChanged() {
        guard wiredRunning else { return }
        switch device {
        case .popPhone: syncButton()
        case .ting:
            tingMicSwap?.setEnabled(hasShortcut)
            syncSound()
        }
    }

    /// What holding the POP Phone's button does, if anything.
    private var holdAction: HoldToTalk.Action? {
        guard hasShortcut else { return nil }
        switch popPhoneMode {
        case .turns: return nil
        case .hold: return shortcuts[.popPhoneHold].map { .hold($0.chord) }
        case .press: return .press(start: shortcuts[.popPhoneDown]?.chord, end: shortcuts[.popPhoneUp]?.chord)
        }
    }

    /// What a squeeze does, if anything.
    private var squeezeAction: HoldToTalk.Action? {
        guard hasShortcut else { return nil }
        switch tingMode {
        case .tap: return shortcuts[.tingHold].map { .press(start: $0.chord, end: nil) }
        case .hold: return shortcuts[.tingHold].map { .hold($0.chord) }
        case .press: return .press(start: shortcuts[.tingStart]?.chord, end: shortcuts[.tingEnd]?.chord)
        }
    }

    func setTingListensForClick(_ isOn: Bool) {
        tingListensForClick = isOn
        preferences.set(isOn, for: .tingListensForClick)
        ting?.listensForClick = isOn
    }

    func checkPermission() {
        let isAllowed = keys?.isAllowed ?? true
        guard isAllowed != canPressKeys else { return }
        canPressKeys = isAllowed
        remote?.updateShortcuts()
        hasAskedForPermission = false
        logger.notice("macOS \(isAllowed ? "now lets" : "no longer lets", privacy: .public) Rotary press keys")
    }

    func askForPermission() {
        keys?.askForPermission()
        hasAskedForPermission = true
        // The menu closes as System Settings opens, so it can't be what looks.
        awaitingPermission?.cancel()
        awaitingPermission = Task { [weak self, permissionPause] in
            for _ in 0..<600 {
                guard !Task.isCancelled, let self else { return }
                checkPermission()
                if canPressKeys { return }
                try? await Task.sleep(for: permissionPause)
            }
        }
    }

    /// For when it isn't in macOS's list and has to be added.
    func showAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    /// The name of the app this is, for macOS lists it by that.
    var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? RotaryAppIdentity.name
    }

    /// Lets go of the keys. The handle or the button may still be down, but it
    /// has to be squeezed again to count.
    private func cancelKeys() {
        handle?.cancel()
        heldButton?.cancel()
    }

    /// Has the button do what its shortcuts say, and listens to how long it is
    /// held if that matters.
    private func syncButton() {
        micSwap?.setEnabled(hasShortcut && popPhoneMode == .turns)
        syncButtonRule()
        followButton()
    }

    private func removeButtonRule() {
        guard isLive, let buttonRule else { return }
        do {
            try buttonRule.remove()
        } catch {
            logger.error("button rule removal failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Rewrites the Karabiner rule so the button presses its shortcuts, or does
    /// nothing if it has none. The press that starts first runs a script that
    /// makes the handset the default input, before the app opens the mic.
    private func syncButtonRule() {
        guard isLive, wiredRunning, let buttonRule, buttonRule.isAvailable else { return }
        guard popPhoneMode == .turns, hasShortcut else {
            return writeButtonRule(
                [],
                description: hasShortcut
                    ? "\(appName) presses the shortcuts itself" : "it has no shortcut, so the button does nothing")
        }
        do {
            try micScript.install()
        } catch {
            buttonRuleError = "Couldn't install the mic-switch script"
            logger.error("mic-switch script install failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard micScript.canRun() else {
            buttonRuleError = "The mic-switch script can't be run by Karabiner"
            logger.error(
                "mic-switch script is not runnable via /bin/sh: \(self.micScript.shellCommand, privacy: .public)")
            return
        }
        let (start, stop) = (shortcuts[.popPhoneStart], shortcuts[.popPhoneStop])
        for shortcut in [start, stop].compactMap(\.self) where shortcut.karabinerEvent == nil {
            buttonRuleError = "Rotary can't send \(shortcut.displayString) through Karabiner"
            return
        }
        let starting = [.shell(micScript.shellCommand), .wait(milliseconds: 250)] + [start?.karabinerEvent].compactMap(\.self)
        let stopping = [stop?.karabinerEvent].compactMap(\.self)
        if start == stop, let start {
            writeButtonRule(starting, description: "swap mic to the handset, then \(start.displayString)")
        } else {
            writeButtonRule(
                starting, stopping: stopping,
                description: "swap mic to the handset, then \(start?.displayString ?? "nothing") to start and "
                    + "\(stop?.displayString ?? "nothing") to stop")
        }
    }

    private func writeButtonRule(
        _ events: [KarabinerEvent], stopping: [KarabinerEvent]? = nil, description: String
    ) {
        do {
            try buttonRule?.write(events: events, stopping: stopping, description: description)
            buttonRuleError = nil
        } catch {
            buttonRuleError = "Couldn't update the Karabiner rule"
            logger.error("button rule write failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Level (the waveform)

    /// The device's current input level, 0…1. Polled by the waveform at
    /// display rate while the menu is open.
    var deviceLevel: Float {
        device == .popPhone ? meter.currentLevel : ting?.level ?? 0
    }

    /// Whether the device's sound is coming in, for the waveform.
    var isHearing: Bool {
        device == .popPhone ? meter.state == .running : isConnected
    }

    /// Rotary Preview shows the menu in its window as well.
    func waveformAppeared() {
        waveforms += 1
        updateMetering()
    }

    func waveformDisappeared() {
        waveforms -= 1
        updateMetering()
    }

    /// Meters the POP Phone if it is there and there is a waveform to draw.
    /// The Ting needs no metering.
    func updateMetering() {
        if device == .popPhone, isConnected, waveforms > 0 { startMetering() } else { stopMetering() }
    }

    public var meterState: HandsetLevelMeter.State {
        meter.state
    }

    /// Opens the handset for metering. Called when the waveform appears (the
    /// menu opened). The mic-swap ignores our own capture.
    func startMetering() {
        guard isLive, isConnected else { return }
        metering?.cancel()
        metering = Task {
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
        metering?.cancel()
        metering = nil
        meter.stop()
    }

    /// Fixes the waveform for previews and the render tool.
    func setPreviewSamples(_ samples: [Float]?) {
        previewSamples = samples
    }

    // MARK: Ting

    private func readTing() {
        guard let ting, wiredRunning else { return }
        noticed(.ting, isIn: ting.isPluggedIn)
        guard device == .ting else { return }
        tingState = ting.state
        let changed = isSqueezed != ting.isSqueezed
        isSqueezed = ting.isSqueezed
        syncSound()
        syncRadio()
        if tingMode == .tap && !tingState.isConnected { handle?.cancel() }
        guard changed else { return }
        if isSqueezed { press.hold() } else { press.letGo() }
        showPress()
        if tingRadioClick, isSqueezed { click(.squeeze) }
        if !isSqueezed {
            handle?.letGo(finishPendingTap: tingMode == .tap)
            // After the shortcut's end, so it isn't in what was recorded.
            if tingRadioClick { click(.letGo) }
        } else if let squeezeAction, !isRecordingShortcut {
            handle?.squeeze(squeezeAction, once: tingRadioClick ? radio.map { radio in { await radio.fallSilent() } } : nil)
        }
    }

    // MARK: Showing a press

    private func buttonPressed() {
        guard wiredRunning, device == .popPhone else { return }
        if isFollowingButton {
            buttonHold?.press()
        } else {
            // Nobody is listening for how long it is held.
            press.tap()
            showPress()
        }
    }

    private func buttonLetGoSignalled() {
        if isFollowingButton { buttonHold?.letGoSignalled() }
    }

    /// Listens to the phone for as long as it is there and how long its button
    /// is held matters.
    private func followButton() {
        let isNeeded = wiredRunning && device == .popPhone && popPhoneMode != .turns && state.isConnected
        guard isNeeded != isFollowingButton else { return }
        guard isNeeded, let buttonHold else { return stopFollowingButton() }
        isFollowingButton = true
        buttonHold.start { [weak self] in self?.readButton() }
    }

    private func stopFollowingButton() {
        guard isFollowingButton else { return }
        isFollowingButton = false
        buttonHold?.stop()
        heldButton?.cancel()
        guard press.isHeld else { return }
        press.letGo()
        showPress()
    }

    private func readButton() {
        guard isFollowingButton, let isHeld = buttonHold?.isHeld, isHeld != press.isHeld else { return }
        if isHeld { press.hold() } else { press.letGo() }
        showPress()
        if !isHeld {
            heldButton?.letGo()
        } else if let holdAction, !isRecordingShortcut {
            heldButton?.squeeze(holdAction)
        }
    }

    private func click(_ click: RadioClick) {
        radio?.play(click, as: tingRadioSound)
        isCueShown = true
        hidingCue?.cancel()
        hidingCue = Task { [weak self] in
            try? await Task.sleep(for: Self.cueLasts)
            if !Task.isCancelled { self?.isCueShown = false }
        }
    }

    /// Says that it is pressed, until a little after it no longer is.
    private func showPress() {
        hidingPress?.cancel()
        isPressShown = true
        guard !press.isHeld else { return }
        hidingPress = Task { [weak self, pressLingers] in
            try? await Task.sleep(for: pressLingers)
            if !Task.isCancelled { self?.isPressShown = false }
        }
    }

    /// Shows a press for the render tool.
    package func setPreviewPress(_ press: DevicePress, isCueShown: Bool = false) {
        self.press = press
        self.isCueShown = isCueShown
    }

    // MARK: Internal

    private func apply(_ state: PopPhoneState) {
        guard wiredRunning else { return }
        if self.state.isConnected, !state.isConnected { buttonRule?.startOver() }
        self.state = state
        syncSound()
        followButton()
        noticed(.popPhone, isIn: state.isConnected)
    }

    // MARK: Following what is plugged in

    private func noticed(_ device: ChosenDevice, isIn: Bool) {
        let was = pluggedIn.updateValue(isIn, forKey: device)
        guard was != isIn else { return }
        // One that was there all along hasn't just been plugged in.
        if isIn, was != nil { arrived.insert(device) } else { arrived.remove(device) }
        following?.cancel()
        following = Task { [weak self, settling] in
            try? await Task.sleep(for: settling)
            // Nobody should lose the microphone they are talking into.
            while !Task.isCancelled, self?.isInUse == true { try? await Task.sleep(for: .milliseconds(250)) }
            guard !Task.isCancelled else { return }
            self?.follow()
        }
    }

    private func follow() {
        guard wiredRunning else { return }
        // If both came together, it stays with the one it had.
        let only = arrived.count == 1 ? arrived.first : nil
        arrived = []
        let isGone = pluggedIn[device] != true && pluggedIn[device.other] == true
        guard let next = only ?? (isGone ? device.other : nil), next != device, detects(next) else { return }
        logger.notice("switching to the \(next.name, privacy: .public)")
        use(next)
    }

    /// Whether the chosen device is there and somebody is talking into it, or
    /// recording a shortcut for it.
    private var isInUse: Bool {
        if isRecordingShortcut { return true }
        guard pluggedIn[device] == true else { return false }
        return isSqueezed || press.isHeld || (device == .popPhone ? micSwap : tingMicSwap)?.status == .active
    }

    /// Overrides the connection state for previews and tests, standing in for
    /// the detection that is not wired up yet.
    func setConnected(_ isConnected: Bool) {
        state.connection = isConnected ? .connected : .disconnected
    }

    /// Sets what is known about the Ting for previews.
    func setTingState(_ state: TingState) {
        tingState = state
    }
}
