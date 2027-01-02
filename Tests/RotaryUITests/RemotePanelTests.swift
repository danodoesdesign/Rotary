import Foundation
import OSLog
import Testing

@testable import RotaryCore
@testable import RotaryUI

@MainActor private final class FakeRemote: RemoteWatching {
    var change: (@MainActor (RemoteConnection) -> Void)?
    var event: (@MainActor (RemoteButton, Bool) -> Void)?
    var availableButtons = Set(RemoteButton.allCases)
    var available = true
    var opens = 0
    func requestVoice() -> Bool {true}
    func start(_ change: @escaping @MainActor (RemoteConnection) -> Void) { self.change = change }
    func refresh() { change?(.disconnected) }
    func stop() {
        change = nil
        silence()
    }
    func listenExclusively(_ receive: @escaping @MainActor (RemoteButton, Bool) -> Void) -> Bool {
        opens += 1
        if available { event = receive }
        return available
    }
    func silence() { event = nil }
}

@MainActor private final class FakeVoice: VoiceHolding {
    var published = false
    var shortcut: (@MainActor (Bool) -> Void)?
    var switchInputWhileHeld = false
    var warmups = 0
    var isStreaming = false
    func publish(_ enabled: Bool) { published = enabled }
    func remoteConnected() { warmups += 1 }
    var presses = 0
    var releases = 0
    var pending: (@MainActor () -> Bool)?
    func press(shortcut: (@MainActor (Bool) -> Void)?, request: @escaping @MainActor () -> Bool) {
        presses += 1
        isStreaming = true
        pending = request
        self.shortcut = shortcut
        shortcut?(true)
    }
    func release() { releases += 1; isStreaming = false; shortcut?(false); shortcut = nil }
    func cancel() { pending = nil; isStreaming = false; shortcut?(false); shortcut = nil }
}

@MainActor
@Suite("Bluetooth beside a wired device")
struct RemotePanelTests {
    private let hid = FakeRemote()
    private let keys = FakeKeys()
    private let shortcut = KeyboardShortcutSpec(keyCode: 49, modifiers: [])
    private let defaults = emptyDefaults()

    @Test("A microphone hold has its own optional shortcut and remembers the ordinary mapping")
    func micActions() {
        let voice = FakeVoice()
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        remote.start()
        defer { remote.stop() }
        hid.change?(.connected)
        remote.assign(shortcut, to: .mic)
        remote.setHold(true, for: .mic)
        let hold = KeyboardShortcutSpec(keyCode: 8, modifiers: [.shift, .command])
        remote.setRemoteMic(true)
        #expect(remote.micHold == nil && voice.published)
        remote.setSwitchInputWhileHeld(true)
        remote.assignMicHold(hold)
        remote.setRemoteMic(false)
        #expect(!voice.published && remote.shortcuts[.mic] == shortcut && remote.holdButtons.contains(.mic))
        let restored = RemotePanel(watcher: nil, keys: nil, defaults: defaults, voice: FakeVoice())
        #expect(!restored.useRemoteMic && restored.voice?.switchInputWhileHeld == true)
        restored.setRemoteMic(true)
        #expect(restored.micHold == hold)
        #expect(restored.shortcuts[.mic] == shortcut && restored.holdButtons.contains(.mic))
        #expect(voice.presses == 0 && keys.taps.isEmpty)
    }

    @Test("Existing dictation uses Fn while held, Mic only stays unassigned, clearing sticks",
          arguments: [true, false])
    func legacyMic(only: Bool) {
        defaults.set(true, forKey: "siriRemote.useMicWithHex")
        defaults.set(only, forKey: "siriRemote.micOnly")
        let voice = FakeVoice()
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        let commands = OSAllocatedUnfairLock(initialState: [HexDictation.Command]())
        let hex = HexDictation(matches: { true }) { command in
            commands.withLock { $0.append(command) }
            return true
        }
        remote.player?.hex = hex
        remote.start()
        defer { remote.stop() }
        hid.change?(.connected)
        for down in [true, true, false, false] { hid.event?(.mic, down) }
        hex.finish()
        #expect(voice.presses == 1 && voice.releases == 1)
        #expect(commands.withLock { $0 } == (only ? [] : [.start, .stop]))
        #expect(keys.log.isEmpty)
        remote.assignMicHold(nil)
        #expect(Preferences(defaults: defaults).remoteMicHold == nil)
    }

    @Test("One held key per voice session, including interruption",
          arguments: ["up", "stop", "disconnect", "edit", "failure", "disable", "quit"])
    func coupledShortcut(reason: String) {
        let voice = FakeVoice()
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        remote.setRemoteMic(true)
        remote.assignMicHold(shortcut)
        remote.start()
        defer { remote.stop() }
        hid.change?(.connected)
        hid.event?(.mic, true)
        hid.event?(.mic, true)
        #expect(keys.held == shortcut.chord && voice.presses == 1)
        switch reason {
        case "stop": remote.stopMicrophone()
        case "disconnect": hid.change?(.disconnected)
        case "edit": remote.assignMicHold(nil)
        case "failure": voice.cancel()
        case "disable": remote.setRemoteMic(false)
        case "quit": remote.stop()
        default: hid.event?(.mic, false)
        }
        #expect(keys.held == nil)
        hid.event?(.mic, false)
        #expect(keys.log == ["press", "release"])
    }

    @Test("A saved toggle cannot latch the A1513 microphone or retry after release")
    func physicalHoldRequired() {
        defaults.set(true, forKey: "siriRemote.toggleMic")
        let voice = FakeVoice()
        let panel = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        panel.start()
        defer { panel.stop() }
        panel.setRemoteMic(true)
        hid.change?(.connected)
        hid.event?(.mic, true)
        hid.event?(.mic, true)
        #expect(voice.pending?() == true && voice.presses == 1)
        #expect(voice.pending?() == true) // retry while held
        hid.event?(.mic, false)
        #expect(voice.pending?() == false && voice.releases == 1)
        hid.event?(.mic, true)
        #expect(voice.presses == 2)
        panel.stopMicrophone()
        #expect(voice.pending?() == false && voice.releases == 2)
        hid.event?(.mic, false)
        #expect(voice.releases == 2)
    }

    @Test("The same input stays published through holds and sleep, and closes on opt-out or quit")
    func persistentInput() {
        let voice = FakeVoice()
        let panel = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        panel.start()
        #expect(!voice.published)
        panel.setRemoteMic(true)
        #expect(voice.published && panel.micHold == nil)
        hid.change?(.connected)
        #expect(voice.warmups == 1 && voice.presses == 0)
        hid.event?(.mic, true)
        hid.event?(.mic, false)
        hid.change?(.disconnected)
        #expect(voice.published && voice.releases == 1)
        panel.stop()
        #expect(!voice.published)
        let next = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        next.start()
        #expect(voice.published && next.micHold == nil)
        next.setRemoteMic(false)
        #expect(!voice.published)
        next.stop()
    }

    @Test("Voice owns just the real mic button until disabled")
    func voiceOverridesShortcut() async throws {
        let voice = FakeVoice()
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        remote.start()
        defer {remote.stop()}
        hid.change?(.connected)
        #expect(!remote.useRemoteMic)
        remote.assign(shortcut, to: .mic)
        remote.setRemoteMic(true)
        hid.event?(.mic,true)
        hid.event?(.mic,true)
        #expect(voice.presses == 1 && voice.pending?() == true)
        hid.event?(.mic,false)
        hid.event?(.mic,false)
        #expect(voice.releases == 1 && voice.pending?() == false)
        #expect(keys.taps.isEmpty && keys.held == nil)
        remote.setRemoteMic(false)
        #expect(remote.shortcuts[.mic] == shortcut)
        hid.event?(.mic,true)
        hid.event?(.mic,false)
        #expect(keys.taps == [shortcut.chord])
    }

    @Test("A delayed mic request cannot survive a disconnect or a shortcut edit")
    func voiceCancellation() {
        let voice = FakeVoice()
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        remote.start()
        defer {remote.stop()}
        hid.change?(.connected)
        remote.setRemoteMic(true)
        #expect(remote.active)
        hid.event?(.mic,true)
        let late = voice.pending
        hid.change?(.disconnected)
        #expect(voice.pending == nil && late?() == false)
        hid.change?(.connected)
        hid.event?(.mic,true)
        remote.setRecording(true)
        #expect(voice.pending == nil && keys.taps.isEmpty)
    }

    @Test("The regular app uses the remote and retains its launch at login control")
    func application() throws {
        defaults.set("ting", forKey: "device")
        defaults.set(true, forKey: "showOnlyWhileConnected")
        // Construct the production model with isolated preferences. Don't
        // start its hardware listeners or register a login item.
        let model = RotaryModel.application(defaults: defaults)
        let remote = try #require(model.remote)
        #expect(model.supportsLaunchAtLogin)
        #expect(!model.isMenuBarItemVisible && model.shelf == .primary)
        remote.pretend(true)
        #expect(model.isMenuBarItemVisible && model.shelf == .both)
        #expect(!remote.active && !remote.hasShortcut)
        remote.openShortcuts()
        #expect(model.editingRemote && model.device == .ting)
        remote.pretend(false)
        #expect(!model.isMenuBarItemVisible && model.shelf == .primary)
    }

    @Test("Discovery, a remote tap and disconnection never take over a squeeze or its audio")
    func simultaneous() async throws {
        let ting = FakeTing()
        let sound = FakeSound()
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        let model = RotaryModel(
            remote: remote, monitor: nil, defaults: defaults, loginItem: FakeLoginItem(),
            systemAudio: nil, soundSelection: sound, soundSettling: .zero, buttonRule: nil,
            ting: ting, keys: keys, buttonHold: nil, radio: nil)
        model.setDevice(.ting)
        let squeeze = KeyboardShortcutSpec(keyCode: 17, modifiers: .control)
        model.setShortcut(squeeze, for: .tingHold)
        remote.assign(shortcut, to: .home)
        remote.assign(KeyboardShortcutSpec(keyCode: 12, modifiers: .control), to: .menu)
        model.setRemoteEnabled(true)
        await model.start()
        defer { model.stop() }
        ting.state = .connected
        ting.isSqueezed = true
        // The wired shortcut begins in its own task after the mic settles.
        for _ in 0..<1000 where keys.held == nil { try await Task.sleep(for: .milliseconds(5)) }
        try #require(keys.held == squeeze.chord)
        let soundBefore = sound.selected
        hid.change?(.connected)
        #expect(hid.opens == 1 && remote.connected && model.isConnected && remote.active)
        hid.event?(.home, true)
        #expect(model.press.isHeld && remote.press.isHeld)
        hid.event?(.home, false)
        hid.event?(.menu, true)
        hid.event?(.menu, false)
        #expect(remote.status == "Key already held")
        #expect(keys.taps == [shortcut.chord])
        #expect(!remote.press.isHeld && model.press.isHeld)
        hid.change?(.disconnected)
        #expect(!remote.connected && hid.event == nil)
        #expect(ting.isListening && model.device == .ting && model.isConnected)
        #expect(keys.held == squeeze.chord)
        #expect(soundBefore == sound.selected)
        ting.isSqueezed = false
        #expect(keys.held == nil)
    }

    @Test("The menu stays available with only Bluetooth and switching the wired device leaves Bluetooth alone")
    func independent() async {
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        let model = RotaryModel(
            remote: remote, monitor: nil, defaults: defaults, loginItem: FakeLoginItem(),
            systemAudio: nil, buttonRule: nil, ting: nil, keys: keys, buttonHold: nil, radio: nil)
        model.setRemoteEnabled(true)
        await model.start()
        hid.change?(.connected)
        model.setShowOnlyWhileConnected(true)
        remote.assign(shortcut, to: .louder)
        remote.openShortcuts()
        model.choose(.fxMic)
        model.choose(.popPhone)
        #expect(remote.connected && !model.isConnected && model.isMenuBarItemVisible)
        #expect(remote.active && hid.opens == 1)
        hid.change?(.disconnected)
        #expect(!model.isMenuBarItemVisible)
        hid.change?(.connected)
        #expect(remote.active && hid.opens == 2)
        #expect(remote.shortcutsExpanded && remote.configuringRemote)
        remote.stop()
        #expect(!remote.active && hid.event == nil)
        remote.start()
        hid.change?(.connected)
        #expect(remote.active && hid.opens == 3)
        #expect(remote.shortcutsExpanded && remote.configuringRemote)
        model.stop()
        #expect(!remote.connected && hid.change == nil && hid.event == nil)
    }

    @Test("A usable assignment takes control until the last is cleared or the app quits")
    func lifetime() throws {
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        remote.start()
        hid.change?(.connected)
        #expect(remote.connected && !remote.active && hid.opens == 0)
        remote.assign(shortcut, to: .louder)
        let old = try #require(hid.event)
        #expect(remote.active && hid.opens == 1)
        remote.assign(shortcut, to: .quieter)
        #expect(hid.opens == 1)
        old(.louder, true)
        old(.louder, false)
        old(.menu, true)
        old(.menu, false)
        #expect(keys.taps == [shortcut.chord])
        remote.assign(nil, to: .louder)
        #expect(remote.active && hid.event != nil)
        remote.assign(nil, to: .quieter)
        #expect(!remote.active && hid.event == nil)
        remote.assign(shortcut, to: .louder)
        old(.louder, true)
        old(.louder, false)
        #expect(keys.taps.count == 1)
        let current = try #require(hid.event)
        current(.louder, true)
        remote.stop()
        #expect(!remote.active && hid.event == nil && !remote.press.isHeld)
        current(.louder, false)
        #expect(keys.taps.count == 1)

        let restored = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        restored.start()
        defer { restored.stop() }
        #expect(restored.shortcuts == [.louder: shortcut] && !restored.active)
        hid.change?(.connected)
        #expect(restored.active)
        hid.event?(.louder, true)
        hid.event?(.louder, false)
        #expect(keys.taps.count == 2)
        #expect(RemoteKeyGroup.names.count == 120)
    }

    @Test("Unavailable controls are marked and cannot take over native media buttons")
    func advertisedControls() {
        hid.availableButtons = [.menu, .playPause, .louder, .quieter]
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        remote.start()
        defer { remote.stop() }
        remote.assign(shortcut, to: .mic)
        hid.change?(.connected)
        #expect(remote.unavailable(.home) && remote.unavailable(.mic))
        #expect(!remote.unavailable(.quieter) && remote.connected)
        #expect(hid.opens == 0 && !remote.active && remote.hasShortcut)
        remote.assign(shortcut, to: .quieter)
        #expect(remote.active)
        hid.event?(.mic, true)
        hid.event?(.mic, false)
        #expect(keys.log.isEmpty)
        remote.assign(nil, to: .quieter)
        #expect(!remote.active && hid.event == nil)
        hid.change?(.disconnected)
        #expect(!remote.unavailable(.mic))
        hid.availableButtons.insert(.mic)
        hid.change?(.connected)
        #expect(remote.active)
    }

    @Test("An existing mic mapping taps once on release and the hold option persists per button")
    func micMode() throws {
        defaults.set(#"{"mic":"8388608:m"}"#, forKey: "shortcut.siriRemote")
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        remote.start()
        hid.change?(.connected)
        let fn = try #require(remote.shortcuts[.mic]?.chord)
        #expect(remote.active && remote.holdButtons.isEmpty)
        hid.event?(.mic, true)
        hid.event?(.mic, true)
        #expect(keys.log.isEmpty)
        hid.event?(.mic, false)
        hid.event?(.mic, false)
        #expect(keys.taps == [fn])
        remote.assign(shortcut, to: .menu)
        remote.setHold(true, for: .mic)
        remote.stop()
        let reopened = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        reopened.start()
        defer { reopened.stop() }
        hid.change?(.connected)
        #expect(reopened.holdButtons == [.mic])
        hid.event?(.mic, true)
        hid.event?(.mic, true)
        #expect(keys.held == fn)
        hid.event?(.mic, false)
        hid.event?(.mic, false)
        #expect(keys.held == nil && keys.log == ["tap", "press", "release"])
        reopened.assign(nil, to: .mic)
        #expect(Preferences(defaults: defaults).remoteHolds.isEmpty)
    }

    @Test("A1513 microphone reports reach the saved Fn mapping with Hex in toggle mode")
    func microphoneToHex() {
        let commands = OSAllocatedUnfairLock(initialState: [HexDictation.Command]())
        let hex = HexDictation(matches: { true }) { command in
            commands.withLock { $0.append(command) }
            return true
        }
        defaults.set(#"{"mic":"8388608:m"}"#, forKey: "shortcut.siriRemote")
        let usage = A1513.Usage(12, 0x04)
        var edges = A1513.Edges()
        func report(_ value: Int) {
            if let button = edges.read(usage, value) { hid.event?(button, value == 1) }
        }
        hid.availableButtons = Set([usage].compactMap { A1513.usages[$0] })
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        remote.player?.hex = hex
        remote.start()
        defer { remote.stop() }
        hid.change?(.connected)
        for value in [0, 1, 1, 0, 0] { report(value) }
        hex.finish()
        #expect(commands.withLock { $0 } == [.toggle])
        remote.setHold(true, for: .mic)
        report(1)
        hex.finish()
        #expect(commands.withLock { $0 } == [.toggle, .start])
        report(0)
        report(1)
        hid.change?(.disconnected)
        hex.finish()
        #expect(commands.withLock { $0 } == [.toggle, .start, .stop, .start, .stop])
        #expect(keys.log.isEmpty)
    }

    @Test("A remote hold is released exactly once when interrupted",
          arguments: ["disconnect", "mode", "edit", "recording", "permission", "quit"])
    func interruptHold(reason: String) throws {
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        remote.start()
        defer { remote.stop() }
        remote.assign(shortcut, to: .mic)
        remote.setHold(true, for: .mic)
        hid.change?(.connected)
        let send = try #require(hid.event)
        send(.mic, true)
        #expect(keys.held == shortcut.chord)
        switch reason {
        case "disconnect": hid.change?(.disconnected)
        case "mode": remote.setHold(false, for: .mic)
        case "edit": remote.assign(nil, to: .mic)
        case "recording": remote.setRecording(true)
        case "permission":
            keys.isAllowed = false
            remote.updateShortcuts()
        default: remote.stop()
        }
        #expect(keys.held == nil)
        send(.mic, false)
        #expect(keys.log == ["press", "release"])
    }

    @Test("Neither a second remote button nor a wired hold steals or releases a held key")
    func competingHolds() {
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        let wired = HoldToTalk(keys: keys, mic: nil, pause: .zero)
        remote.start()
        defer { remote.stop() }
        for button in [RemoteButton.mic, .menu] {
            remote.assign(shortcut, to: button)
            remote.setHold(true, for: button)
        }
        hid.change?(.connected)
        hid.event?(.mic, true)
        hid.event?(.menu, true)
        hid.event?(.menu, false)
        wired.squeeze(.hold(shortcut.chord))
        wired.letGo()
        #expect(keys.log == ["press"])
        hid.event?(.mic, false)
        wired.squeeze(.hold(shortcut.chord))
        hid.event?(.mic, true)
        hid.event?(.mic, false)
        #expect(keys.log == ["press", "release", "press"])
        wired.letGo()
        #expect(keys.held == nil)
    }

    @Test("A shortcut edit, recording or a reconnection cannot complete an earlier press")
    func boundary() throws {
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        remote.start()
        defer { remote.stop() }
        remote.assign(shortcut, to: .menu)
        hid.change?(.connected)
        let old = try #require(hid.event)
        old(.menu, true)
        let replacement = KeyboardShortcutSpec(keyCode: 49, modifiers: .option)
        remote.assign(replacement, to: .menu)
        old(.menu, false)
        old(.menu, true)
        remote.setRecording(true)
        old(.menu, false)
        old(.menu, true)
        remote.setRecording(false)
        old(.menu, false)
        #expect(keys.taps.isEmpty && remote.active)
        old(.menu, true)
        remote.refresh()
        #expect(hid.event == nil && !remote.active && !remote.press.isHeld)
        hid.change?(.connected)
        old(.menu, false)
        hid.event?(.menu, false)
        #expect(keys.taps.isEmpty)
        hid.event?(.menu, true)
        hid.event?(.menu, false)
        #expect(keys.taps == [replacement.chord])
    }

    @Test("Simulation never sends keys and denial, unavailable control and multiple remotes fail closed")
    func safety() {
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        remote.start()
        defer { remote.stop() }
        remote.assign(shortcut, to: .mic)
        remote.pretend(true)
        for button in RemoteButton.allCases { remote.simulate(button) }
        #expect(remote.press.count == 6 && keys.log.isEmpty && hid.opens == 0)
        keys.isAllowed = false
        hid.change?(.connected)
        #expect(!remote.isPretending && !remote.canPretend)
        #expect(!remote.active && hid.opens == 0 && remote.problem != nil)
        keys.isAllowed = true
        hid.available = false
        remote.updateShortcuts()
        #expect(!remote.active && remote.problem != nil && hid.opens == 1 && hid.event == nil)
        hid.available = true
        remote.refresh()
        hid.change?(.connected)
        #expect(remote.active && remote.problem == nil)
        hid.change?(.ambiguous)
        #expect(!remote.connected && hid.event == nil)
        hid.change?(.connected)
        hid.event?(.mic, true)
        keys.isAllowed = false
        hid.event?(.mic, false)
        #expect(keys.log.isEmpty && !remote.active && hid.event == nil)
        keys.isAllowed = true
        remote.updateShortcuts()
        #expect(remote.active)
        keys.isAllowed = false
        remote.updateShortcuts()
        #expect(!remote.active && hid.event == nil)
    }

    @Test("Only present editors appear, and the saved selection survives a disconnect")
    func connectedEditors() async {
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        let model = RotaryModel(
            remote: remote, monitor: nil, defaults: defaults, loginItem: FakeLoginItem(),
            systemAudio: nil, buttonRule: nil, ting: nil, keys: keys, buttonHold: nil, radio: nil)
        // The POP Phone ships with a default assignment. This scenario
        // needs an unmapped wired device beside the mapped remote.
        model.setDevice(.ting)
        remote.assign(shortcut, to: .menu)
        model.setRemoteEnabled(true)
        await model.start()
        defer { model.stop() }
        #expect(model.shelf == .primary && !model.editingRemote)
        #expect(model.shortcutSummary == "None")
        hid.change?(.connected)
        #expect(model.shelf == .both && !model.editingRemote)
        remote.openShortcuts()
        #expect(model.editingRemote && model.shortcutSummary == nil)
        hid.change?(.disconnected)
        #expect(model.shelf == .primary && !model.editingRemote)
        #expect(remote.shortcutsExpanded && model.shortcutSummary == "None")
        hid.change?(.ambiguous)
        #expect(model.shelf == .primary && !model.editingRemote)
        hid.change?(.connected)
        #expect(model.editingRemote && remote.shortcuts[.menu] == shortcut)
        remote.configuringRemote = false
        model.setWiredEnabled(false)
        #expect(model.shelf == .secondary && model.editingRemote)
        hid.change?(.disconnected)
        #expect(model.shelf == .empty && !model.editingRemote)
        model.setWiredEnabled(true)
        #expect(model.shelf == .primary && !model.editingRemote)
        remote.pretend(true)
        #expect(model.shelf == .both && !remote.active)
        remote.pretend(false)
        #expect(model.shelf == .primary)
    }

    @Test("Turning wired off stops listening and restores sound, keeping a live Bluetooth mapping")
    func suspendWired() async throws {
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults)
        let ting = FakeTing()
        let phone = FakePhone()
        let button = FakeButton()
        let sound = FakeSound()
        let model = RotaryModel(
            remote: remote, monitor: phone, defaults: defaults, loginItem: FakeLoginItem(),
            systemAudio: nil, soundSelection: sound, soundSettling: .zero, buttonRule: nil,
            ting: ting, keys: keys, button: button, buttonHold: nil, radio: nil)
        model.choose(.fxMic)
        model.setTingTakesInput(true)
        sound.plug(FakeSound.adapter)
        remote.assign(shortcut, to: .menu)
        model.setRemoteEnabled(true)
        await model.start()
        defer { model.stop() }
        hid.change?(.connected)
        ting.isPluggedIn = true
        ting.state = .connected
        ting.isSqueezed = true
        #expect(ting.isListening && phone.isWatching && button.isListening && model.press.isHeld)
        #expect(sound.input == "adapter")
        let oldCallback = try #require(phone.onChange)
        model.setWiredEnabled(false)
        #expect(!phone.isWatching && !ting.isWatching && !ting.isListening && !button.isListening)
        #expect(!model.press.isHeld && !model.isConnected && model.following == nil)
        #expect(sound.input == "studio")
        #expect(remote.active && model.shelf == .secondary && hid.opens == 1)
        hid.event?(.menu, true)
        hid.event?(.menu, false)
        #expect(keys.taps == [shortcut.chord])
        ting.isSqueezed = false
        model.setWiredEnabled(true)
        oldCallback(PopPhoneState(connection: .connected))
        await Task.yield()
        #expect(!model.state.isConnected && model.choice == .fxMic)
        #expect(ting.isWatching && ting.isListening && button.isListening && phone.isWatching)
        #expect(model.shelf == .both && remote.active && hid.opens == 1)
    }

    @Test("Remote only survives restart, stays recoverable and does not change standard Rotary")
    func independentStartup() async {
        let phone = FakePhone()
        let ting = FakeTing()
        func make(_ hasRemote: Bool) -> RotaryModel {
            let remote = hasRemote ? RemotePanel(watcher: hid, keys: keys, defaults: defaults) : nil
            return RotaryModel(
                remote: remote, monitor: phone, defaults: defaults, loginItem: FakeLoginItem(),
                systemAudio: nil, buttonRule: nil, ting: ting, keys: keys, buttonHold: nil, radio: nil)
        }
        let first = make(true)
        first.setShowOnlyWhileConnected(true)
        first.setRemoteEnabled(true)
        first.setWiredEnabled(false)
        #expect(first.isMenuBarItemVisible)
        let model = make(true)
        await model.start()
        #expect(!phone.isWatching && !ting.isWatching && !model.wiredEnabled)
        #expect(!model.isMenuBarItemVisible && model.shelf == .empty)
        model.revealMenuBarItem()
        #expect(model.isMenuBarItemVisible)
        hid.change?(.connected)
        #expect(model.shelf == .secondary && model.isMenuBarItemVisible)
        hid.change?(.disconnected)
        #expect(!model.isMenuBarItemVisible)
        model.refresh()
        #expect(ting.refreshes == 0)
        model.stop()
        let standard = make(false)
        standard.setWiredEnabled(false)
        #expect(standard.wiredEnabled && standard.shelf == .primary)
    }

    @Test("A new installation only starts the wired detectors and each can be disabled independently")
    func detection() async throws {
        let phone = FakePhone(), ting = FakeTing(), button = FakeButton()
        func make() -> RotaryModel {
            RotaryModel(remote: RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: FakeVoice()),
                        monitor: phone, defaults: defaults, loginItem: FakeLoginItem(),
                        systemAudio: nil, buttonRule: nil, ting: ting, keys: keys, button: button,
                        buttonHold: nil, radio: nil)
        }
        let model = make()
        await model.start()
        defer { model.stop() }
        #expect(phone.isWatching && ting.isWatching && !model.remoteEnabled && hid.change == nil)
        model.refresh()
        #expect(hid.change == nil)
        model.setDetection(.popPhone, enabled: false)
        #expect(!phone.isWatching && !button.isListening && ting.isWatching && model.device == .ting)
        model.choose(.popPhone)
        #expect(model.device == .ting)
        model.setRemoteEnabled(true)
        hid.change?(.connected)
        model.remote?.assign(shortcut, to: .menu)
        model.remote?.setHold(true, for: .menu)
        hid.event?(.menu, true)
        model.setDetection(.ting, enabled: false)
        #expect(!ting.isWatching && !phone.isWatching && model.shelf == .secondary)
        #expect(keys.held == shortcut.chord)
        model.setShowOnlyWhileConnected(true)
        model.setRemoteEnabled(false)
        #expect(keys.held == nil && hid.change == nil && hid.event == nil)
        #expect(model.shelf == .empty && model.isMenuBarItemVisible)
        model.setDetection(.popPhone, enabled: true)
        #expect(phone.isWatching && !ting.isWatching && model.device == .popPhone)
        let saved = make()
        #expect(saved.phoneEnabled && !saved.tingEnabled && !saved.remoteEnabled)
    }

    @Test("Legacy remote users keep their microphone and shortcut choices until opting out")
    func upgradeDetection() async {
        defaults.set(true, forKey: "siriRemote.useMicWithHex")
        defaults.set(true, forKey: "siriRemote.switchInputWhileHeld")
        let voice = FakeVoice()
        let remote = RemotePanel(watcher: hid, keys: keys, defaults: defaults, voice: voice)
        let model = RotaryModel(remote: remote, monitor: nil, defaults: defaults,
                                loginItem: FakeLoginItem(), systemAudio: nil, buttonRule: nil,
                                ting: nil, keys: keys, buttonHold: nil, radio: nil)
        await model.start()
        defer { model.stop() }
        #expect(model.remoteEnabled && voice.published && voice.switchInputWhileHeld)
        model.setRemoteEnabled(false)
        #expect(!voice.published && hid.change == nil && remote.useRemoteMic)
        #expect(!RotaryModel.application(defaults: defaults).remoteEnabled)
    }
}
