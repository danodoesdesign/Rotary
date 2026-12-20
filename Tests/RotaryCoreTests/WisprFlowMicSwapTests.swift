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
    func startObserving(watchedDeviceNamed watchedName: String, onChange: @escaping @Sendable () -> Void) {}
    func stopObserving() {}
}

@MainActor
@Suite("Wispr Flow mic-swap")
struct WisprFlowMicSwapTests {
    private let pop = "Native Union POP Phone"
    private let flow = "com.electron.wispr-flow.helper"
    private let siri = "com.apple.CoreSpeech"

    private func make(_ audio: FakeSystemAudio) -> WisprFlowMicSwap {
        WisprFlowMicSwap(
            audio: audio, popName: pop, fallbackInputName: "MacBook Pro Microphone",
            capturingBundleIdentifierPrefixes: ["com.electron.wispr-flow"]
        )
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
}
