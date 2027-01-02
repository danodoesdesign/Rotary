import Testing

@testable import RotaryCore

/// A scriptable stand-in for Core Audio. `setDefaultInput` mutates `defaultName`
/// the way the real system does, so the controller sees its own change on the
/// next `evaluate()`. `capturing` lists the bundle identifiers running input.
final class FakeSystemAudio: SystemAudioControlling, @unchecked Sendable {
    var defaultName: String?
    var capturing: [String] = []
    var builtIn: String? = "MacBook Pro Microphone"
    var setCalls: [String] = []

    init(defaultName: String? = "MacBook Pro Microphone") {
        self.defaultName = defaultName
    }

    func defaultInputName() -> String? { defaultName }

    func setDefaultInput(named name: String) -> Bool {
        setCalls.append(name)
        defaultName = name
        return true
    }

    func builtInInputName() -> String? { builtIn }
    func capturingInputBundleIdentifiers() -> [String] { capturing }
    func refresh(_ done: @escaping @MainActor @Sendable () -> Void) { done() }
    func startObserving(watchedDeviceNamed watchedName: String, onChange: @escaping @Sendable () -> Void) {}
    func stopObserving() {}
}

@MainActor
@Suite("Mic swap")
struct MicSwapTests {
    private let pop = "Native Union POP Phone"
    private let flow = "com.electron.wispr-flow.helper"
    private let siri = "com.apple.CoreSpeech"

    private func make(_ audio: FakeSystemAudio) -> MicSwap {
        MicSwap(audio: audio, deviceName: { pop }, fallbackInputName: "MacBook Pro Microphone")
    }

    @Test("Enabling while resting leaves the mic alone and reads as ready")
    func enableResting() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        swap.setEnabled(true)
        #expect(swap.status == .ready)
        #expect(audio.setCalls.isEmpty)
    }

    @Test("A handset session restores the previous mic when it goes idle")
    func sessionRestoresOnIdle() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        swap.setEnabled(true)

        // Karabiner switched the default to the handset before Flow opened it.
        audio.defaultName = pop
        swap.evaluate()
        #expect(swap.status == .active)
        #expect(audio.setCalls.isEmpty, "must not restore before capture begins")

        // Flow opens the handset.
        audio.capturing = [flow]
        swap.evaluate()
        #expect(swap.status == .active)

        // Dictation ends: the handset stops capturing.
        audio.capturing = []
        swap.evaluate()
        #expect(swap.status == .ready)
        #expect(audio.setCalls == ["MacBook Pro Microphone"])
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("A device the user keeps as the mic is never taken away, and the end of a recording is still noticed")
    func kept() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        var ended = 0
        swap.onRecordingEnded = { ended += 1 }
        swap.isKept = { true }
        swap.setEnabled(true)
        audio.defaultName = pop
        swap.evaluate()
        #expect(swap.status == .ready, "nobody handed it over")
        audio.capturing = [flow]
        swap.evaluate()
        #expect(swap.status == .active)
        audio.capturing = []
        swap.evaluate()
        #expect(swap.status == .ready && ended == 1)
        swap.setEnabled(false)
        #expect(audio.defaultName == pop && audio.setCalls.isEmpty)
    }

    @Test("It says when a recording has ended, and not when nothing was recorded")
    func saysSo() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        var ended = 0
        swap.onRecordingEnded = { ended += 1 }
        swap.setEnabled(true)
        audio.defaultName = pop
        swap.evaluate()
        swap.armTimeoutFired()
        #expect(ended == 0)
        audio.defaultName = pop
        swap.evaluate()
        audio.capturing = [flow]
        swap.evaluate()
        #expect(ended == 0)
        audio.capturing = []
        swap.evaluate()
        swap.evaluate()
        #expect(ended == 1)
    }

    @Test("The old inversion cannot happen: an independent stop still ends on the normal mic")
    func inversionBugCannotRecur() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        swap.setEnabled(true)

        // Session 1 runs, then Flow ends on its own (timeout/Escape) — no press.
        audio.defaultName = pop
        swap.evaluate()
        audio.capturing = [flow]
        swap.evaluate()
        audio.capturing = []
        swap.evaluate()
        #expect(audio.defaultName == "MacBook Pro Microphone")

        // Session 2: a fresh press re-switches to the handset and Flow records.
        audio.defaultName = pop
        swap.evaluate()
        audio.capturing = [flow]
        swap.evaluate()
        #expect(audio.defaultName == pop, "the handset is the mic while Flow records")
        audio.capturing = []
        swap.evaluate()
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("A hand-off that never captures is restored by the grace timeout")
    func armTimeoutRestores() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        swap.setEnabled(true)

        audio.defaultName = pop
        swap.evaluate()
        #expect(audio.setCalls.isEmpty)

        swap.armTimeoutFired()
        #expect(swap.status == .ready)
        #expect(audio.setCalls == ["MacBook Pro Microphone"])
    }

    @Test("Enabling while already stuck on the handset schedules a restore")
    func enableWhileStuck() {
        let audio = FakeSystemAudio(defaultName: "Native Union POP Phone")
        let swap = make(audio)
        swap.setEnabled(true)
        // Nothing is capturing, so it's stale — the grace timeout cleans it up.
        #expect(audio.setCalls.isEmpty)
        swap.armTimeoutFired()
        #expect(audio.setCalls == ["MacBook Pro Microphone"])
    }

    @Test("The restore target follows whatever non-handset mic was in use")
    func tracksPreviousDefault() {
        let audio = FakeSystemAudio(defaultName: "Studio Mic")
        let swap = make(audio)
        swap.setEnabled(true)

        audio.defaultName = pop
        swap.evaluate()
        audio.capturing = [flow]
        swap.evaluate()
        audio.capturing = []
        swap.evaluate()
        #expect(audio.defaultName == "Studio Mic")
    }

    @Test("Disabling never strands the mic on the handset")
    func disableRestores() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        swap.setEnabled(true)
        audio.defaultName = pop
        swap.evaluate()
        audio.capturing = [flow]
        swap.evaluate()

        swap.setEnabled(false)
        #expect(swap.status == .off)
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("Siri's listener and the Sound settings meter never hold the handset")
    func otherCapturersDoNotHold() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        swap.setEnabled(true)
        audio.defaultName = pop
        swap.evaluate()
        audio.capturing = [flow, siri]
        swap.evaluate()
        #expect(swap.status == .active)

        // Flow stops; Siri's listener and the settings meter keep capturing
        // from the default input, which is still the handset.
        audio.capturing = [siri, "com.apple.systempreferences"]
        swap.evaluate()
        #expect(swap.status == .ready)
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("A hand-off with only other capturers present is restored by the grace timeout")
    func otherCapturersDoNotArm() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        swap.setEnabled(true)
        audio.defaultName = pop
        audio.capturing = [siri]
        swap.evaluate()
        #expect(swap.status == .active)
        #expect(audio.setCalls.isEmpty, "still within the grace window")
        swap.armTimeoutFired()
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("Flow's helper processes count as Flow")
    func helperCountsAsFlow() {
        let audio = FakeSystemAudio()
        let swap = make(audio)
        swap.setEnabled(true)
        audio.defaultName = pop
        swap.evaluate()
        audio.capturing = ["com.electron.wispr-flow.helper.renderer"]
        swap.evaluate()
        #expect(swap.status == .active)
        audio.capturing = []
        swap.evaluate()
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("Falls back to the built-in mic when there is no prior default")
    func fallsBackToBuiltIn() {
        let audio = FakeSystemAudio(defaultName: "Native Union POP Phone")
        audio.builtIn = "MacBook Pro Microphone"
        let swap = make(audio)
        swap.setEnabled(true)
        swap.armTimeoutFired()
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("Any app counts, unless it was recording already")
    func anyApp() {
        let audio = FakeSystemAudio()
        audio.capturing = ["org.example.meeting"]
        let swap = make(audio)
        swap.setEnabled(true)
        audio.defaultName = pop
        swap.evaluate()
        audio.capturing.append("org.example.voice")
        swap.evaluate()
        #expect(audio.defaultName == pop)
        audio.capturing = ["org.example.meeting"]
        swap.evaluate()
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    // MARK: The Ting, which takes the mic itself

    private func makeTing(_ audio: FakeSystemAudio, stillness: Duration = .zero) -> MicSwap {
        let swap = MicSwap(audio: audio, deviceName: { "USB Audio Device" }, armsItself: false, stillness: stillness)
        swap.setEnabled(true)
        return swap
    }

    @Test("A squeeze takes the mic, and it goes back when the recording ends")
    func takes() {
        let audio = FakeSystemAudio(defaultName: "Studio Mic")
        let swap = makeTing(audio)
        swap.take()
        #expect(audio.defaultName == "USB Audio Device")
        audio.capturing = [flow]
        swap.evaluate()
        swap.letGo()
        #expect(audio.defaultName == "USB Audio Device", "Flow is still finishing")
        audio.capturing = []
        swap.evaluate()
        #expect(audio.defaultName == "Studio Mic")
    }

    @Test("It keeps the mic for as long as it is squeezed, whoever records")
    func keeps() {
        let audio = FakeSystemAudio()
        let swap = makeTing(audio)
        swap.take()
        swap.armTimeoutFired()
        #expect(audio.defaultName == "USB Audio Device")
        swap.letGo()
        swap.armTimeoutFired()
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("The mic goes back even if the Ting is no longer listened to", arguments: [true, false])
    func goesBackAfterwards(isQuitting: Bool) {
        let audio = FakeSystemAudio(defaultName: "Studio Mic")
        var name: String? = "USB Audio Device"
        let swap = MicSwap(audio: audio, deviceName: { name }, armsItself: false, stillness: .zero)
        swap.setEnabled(true)
        swap.take()
        // Its name goes first, both when Rotary quits and when it stops listening.
        name = nil
        swap.letGo()
        if isQuitting { swap.setEnabled(false) } else { swap.armTimeoutFired() }
        #expect(audio.defaultName == "Studio Mic")
    }

    @Test("Squeezing again while the last recording is ending keeps the mic")
    func again() {
        let audio = FakeSystemAudio()
        let swap = makeTing(audio)
        swap.take()
        audio.capturing = [flow]
        swap.evaluate()
        swap.letGo()
        swap.take()
        audio.capturing = []
        swap.evaluate()
        #expect(audio.defaultName == "USB Audio Device")
        swap.letGo()
        #expect(audio.defaultName == "MacBook Pro Microphone")
    }

    @Test("A Ting that is always the mic is left alone")
    func alwaysTheMic() {
        let audio = FakeSystemAudio(defaultName: "USB Audio Device")
        let swap = makeTing(audio)
        swap.take()
        swap.letGo()
        swap.evaluate()
        swap.setEnabled(false)
        #expect(audio.setCalls.isEmpty)
    }

    // MARK: An app that keeps its microphone open

    private let hex = "anomaly.hex"

    @Test("A listener open before the squeeze cannot pin the microphone")
    func preexistingListener() {
        let audio = FakeSystemAudio(defaultName: "Studio Mic")
        audio.capturing = ["always.listening"]
        let swap = makeTing(audio)
        swap.take()
        audio.capturing.append(hex)
        swap.evaluate()
        swap.letGo()
        #expect(audio.defaultName == "USB Audio Device")
        audio.capturing = ["always.listening"]
        swap.evaluate()
        #expect(audio.setCalls == ["USB Audio Device", "Studio Mic"])
    }

    @Test("Another squeeze during the settling period keeps the input")
    func alwaysOpen() {
        let audio = FakeSystemAudio()
        audio.capturing = [hex]
        let swap = makeTing(audio, stillness: .seconds(60))
        for _ in 0..<3 {
            swap.take()
            swap.evaluate()
            swap.letGo()
            swap.armTimeoutFired()
            audio.capturing = []
            swap.evaluate()
            audio.capturing = [hex]
            swap.evaluate()
        }
        #expect(audio.setCalls == ["USB Audio Device"], "one change, however often it is squeezed")
    }

    @Test("Once nobody has recorded for a while, it goes back, once")
    func goesBackOnce() async throws {
        let audio = FakeSystemAudio(defaultName: "Studio Mic")
        audio.capturing = [hex, siri]
        let swap = makeTing(audio, stillness: .milliseconds(50))
        swap.take()
        swap.letGo()
        swap.armTimeoutFired()
        swap.evaluate()
        #expect(audio.defaultName == "USB Audio Device")
        audio.capturing = [siri]
        swap.evaluate()
        #expect(audio.defaultName == "USB Audio Device", "it may only be opening it again")
        try await Task.sleep(for: .milliseconds(60))
        swap.evaluate()
        swap.evaluate()
        #expect(audio.setCalls == ["USB Audio Device", "Studio Mic"])
    }

    @Test("An app that is always recording isn't taken for one that has stopped")
    func alwaysOpenHasNotStopped() {
        let audio = FakeSystemAudio()
        audio.capturing = [hex]
        let swap = makeTing(audio)
        for _ in 0..<2 {
            swap.take()
            audio.capturing = []
            swap.evaluate()
            #expect(!swap.hasStopped, "or the keys that end it would never be pressed")
            audio.capturing = [hex]
            swap.letGo()
            swap.armTimeoutFired()
        }
    }

    @Test("Another mic picked by hand while it waits stands")
    func pickedWhileWaiting() {
        let audio = FakeSystemAudio()
        let swap = makeTing(audio)
        swap.take()
        audio.capturing = [hex]
        swap.evaluate()
        swap.letGo()
        #expect(audio.defaultName == "USB Audio Device")
        audio.defaultName = "Studio Mic"
        swap.evaluate()
        audio.capturing = []
        swap.evaluate()
        #expect(audio.defaultName == "Studio Mic" && audio.setCalls.count == 1)
    }

    @Test("A Ting that is kept as the mic is neither taken nor handed back")
    func keptTing() {
        let audio = FakeSystemAudio()
        let swap = makeTing(audio)
        swap.isKept = { true }
        swap.take()
        swap.letGo()
        swap.armTimeoutFired()
        swap.setEnabled(false)
        #expect(audio.setCalls.isEmpty)
    }
}
