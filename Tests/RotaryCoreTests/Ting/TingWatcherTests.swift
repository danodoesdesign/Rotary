import Foundation
import Testing

@testable import RotaryCore

@MainActor
@Suite("Watching for the Ting, on made-up sound")
struct TingWatcherTests {
    private let adapter = AudioDevice(
        object: 7, uid: "usb-1", name: "USB Audio Device", model: "USB Audio Device:0D8C:0014")

    private func squeeze() -> MadeUpSound {
        var sound = MadeUpSound()
        sound.rest(1.5)
        sound.talk(words: 2)
        sound.rest(1.5)
        return sound
    }

    private func wait(for condition: () -> Bool) async {
        for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    private func watcher(
        _ ear: FakeEar, check: RestingCheck? = nil, pause: Duration = .milliseconds(5),
        devices: (() -> [AudioDevice])? = nil
    ) -> TingWatcher {
        TingWatcher(devices: devices ?? { [adapter] in [adapter] }, ear: ear, check: check, pause: pause)
    }

    @Test("It listens for as long as the adapter is there, and to nothing else")
    func whileThere() async {
        let ear = FakeEar()
        var devices: [AudioDevice] = []
        let watcher = watcher(ear) { devices }
        watcher.start {}
        try? await Task.sleep(for: .milliseconds(40))
        #expect(ear.opened.isEmpty)
        #expect(watcher.state == .noAdapter)

        devices = [adapter]
        watcher.refresh()
        await wait { ear.isListening }
        #expect(ear.opened == ["usb-1"])
        #expect(watcher.state == .unsure)

        devices = []
        watcher.refresh()
        #expect(!ear.isListening)
        #expect(watcher.state == .noAdapter)
        watcher.stop()
    }

    @Test("It can know the adapter is there without opening its microphone")
    func notListening() async {
        let ear = FakeEar()
        let watcher = watcher(ear)
        watcher.isListening = false
        watcher.start {}
        try? await Task.sleep(for: .milliseconds(40))
        #expect(watcher.isPluggedIn)
        #expect(watcher.state == .noAdapter)
        #expect(ear.opened.isEmpty)

        watcher.isListening = true
        await wait { ear.isListening }
        #expect(ear.isListening)
        watcher.isListening = false
        #expect(!ear.isListening)
        #expect(watcher.isPluggedIn)
        watcher.stop()
        #expect(!watcher.isPluggedIn)
    }

    @Test("A squeeze connects it, it goes on listening, and stopping closes the microphone")
    func connects() async {
        let ear = FakeEar()
        let watcher = watcher(ear)
        watcher.start {}
        await wait { ear.isListening }
        ear.hear(squeeze())
        await wait { watcher.state == .connected }
        #expect(watcher.state == .connected)
        #expect(watcher.level == 0, "it is quiet again")
        var word = MadeUpSound(seed: 9)
        word.talk(words: 1)
        ear.hear(word)
        #expect(watcher.level > 0.2)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(ear.isListening)
        #expect(ear.opened.count == 1)

        watcher.stop()
        #expect(!ear.isListening)
        #expect(watcher.state == .noAdapter, "nothing is known while nobody listens")
        watcher.refresh()
        try? await Task.sleep(for: .milliseconds(40))
        #expect(!ear.isListening, "refreshing does not start it again")
    }

    @Test("Stopping while the adapter is still opening closes that too")
    func stoppedWhileOpening() async {
        let ear = FakeEar(delay: .milliseconds(40))
        let watcher = watcher(ear)
        watcher.start {}
        await wait { ear.opened.count == 1 }
        watcher.stop()
        try? await Task.sleep(for: .milliseconds(120))
        #expect(!ear.isListening, "the microphone is on, and nobody asked")

        watcher.start {}
        await wait { ear.opened.count == 2 }
        watcher.stop()
        watcher.start {}
        await wait { ear.opened.count == 3 && ear.isListening }
        try? await Task.sleep(for: .milliseconds(120))
        #expect(ear.isListening)
        watcher.stop()
        #expect(!ear.isListening)
    }

    @Test("Without the microphone it says so")
    func noMicrophone() async {
        let ear = FakeEar(isAllowed: false)
        let watcher = watcher(ear)
        watcher.start {}
        await wait { watcher.state == .noMicrophone }
        #expect(watcher.state == .noMicrophone)
        #expect(ear.opened.isEmpty)
        watcher.stop()
    }

    @Test("It does not ask for a squeeze that it could not hear, and Refresh tries again")
    func willNotOpen() async {
        let ear = FakeEar(opens: false)
        let watcher = watcher(ear)
        watcher.start {}
        await wait { watcher.state == .adapterCannotHear }
        #expect(watcher.state == .adapterCannotHear)
        watcher.refresh()
        await wait { ear.opened.count == 2 }
        #expect(ear.opened.count == 2)
        watcher.stop()
    }

    @Test("The handle is let go if the sound stops, the adapter goes or nobody listens", arguments: 0..<3)
    func neverHeldForLong(end: Int) async throws {
        let ear = FakeEar()
        var devices = [adapter]
        let watcher = watcher(ear, check: try taughtCheck()) { devices }
        var isSqueezed = false
        watcher.start { isSqueezed = watcher.isSqueezed }
        await wait { ear.isListening }
        await rest(ear, at: -84) { watcher.state == .connected }
        var sound = MadeUpSound(seed: 50)
        sound.rest(1, at: -84)
        sound.talk(words: 1)
        ear.hear(sound)
        await wait { isSqueezed }
        #expect(isSqueezed)
        #expect(watcher.adapterName == adapter.name)

        switch end {
        case 0: break
        case 1:
            devices = []
            watcher.refresh()
        default: watcher.stop()
        }
        await wait { !watcher.isSqueezed }
        #expect(!watcher.isSqueezed)
        watcher.stop()
    }

    @Test("A new sample rate, which starts the sound afresh, does no harm")
    func newRate() async {
        let ear = FakeEar()
        let watcher = watcher(ear)
        watcher.start {}
        await wait { ear.isListening }
        var long = MadeUpSound(seed: 3)
        long.rest(4)
        ear.hear(long)
        try? await Task.sleep(for: .milliseconds(40))
        _ = await ear.start(adapter)
        ear.hear(squeeze())
        await wait { watcher.state == .connected }
        #expect(watcher.state == .connected)
        watcher.stop()
    }

    @Test("A line that stops delivering sound is taken to be gone")
    func soundStops() async {
        let ear = FakeEar()
        let watcher = watcher(ear, pause: .milliseconds(20))
        watcher.start {}
        await wait { ear.isListening }
        for _ in 0..<400 where watcher.state != .noAdapter { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(watcher.state == .noAdapter)
        #expect(!ear.isListening)
        watcher.stop()
    }

    /// A made-up adapter that hisses 8 dB louder with nothing in it.
    private func taughtCheck() throws -> RestingCheck {
        func take(_ level: Double, _ seed: UInt64) -> [SoundPrint] {
            var sound = MadeUpSound(seed: seed)
            sound.rest(4, at: level)
            return sound.heard.quiet
        }
        return try #require(
            RestingCheck(
                empty: [take(-76, 1), take(-75.5, 2), take(-76.4, 3)],
                pluggedIn: [take(-84, 4), take(-84.3, 5), take(-83.6, 6)],
                restingLevel: -84, model: adapter.model, inputVolume: nil))
    }

    /// Plays silence at a level, two seconds at a time, until something happens.
    private func rest(_ ear: FakeEar, at level: Double, until condition: () -> Bool) async {
        for seed in 30..<40 as Range<UInt64> where !condition() {
            var sound = MadeUpSound(seed: seed)
            sound.rest(2, at: level)
            ear.hear(sound)
            for _ in 0..<20 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        }
    }

    @Test("A silent USB stream reports no signal and Refresh reopens just that stream")
    func silentStream() async throws {
        let ear = FakeEar()
        let watcher = watcher(ear, check: .measured)
        var states: [TingState] = []
        watcher.start { states.append(watcher.state) }
        defer { watcher.stop() }
        await wait { ear.isListening }
        ear.hear(Array(repeating: Float(-112), count: 210))
        await wait { states.contains(.noSignal) }
        try #require(watcher.state == .noSignal)
        #expect(!watcher.isSqueezed)
        #expect(watcher.isPluggedIn)
        #expect(ear.opened.count == 1)
        watcher.refresh()
        await wait { ear.opened.count == 2 && ear.isListening }
        #expect(ear.opened == ["usb-1", "usb-1"])
        #expect(watcher.state == .unsure)
        watcher.refresh()
        #expect(ear.isListening)
        #expect(ear.opened.count == 2)
    }

    @Test("A brief interruption or a different gain is not a silent calibrated stream", arguments: [false, true])
    func quietInput(changedGain: Bool) async {
        var device = adapter
        if changedGain { device.inputVolume = 0.1 }
        let ear = FakeEar()
        let watcher = watcher(ear, check: .measured) { [device] in [device] }
        var noSignal = false
        watcher.start { if watcher.state == .noSignal { noSignal = true } }
        defer { watcher.stop() }
        await wait { ear.isListening }
        ear.hear(Array(repeating: Float(-112), count: changedGain ? 300 : 190))
        try? await Task.sleep(for: .milliseconds(60))
        #expect(!noSignal)
        #expect(watcher.state == .unsure)
    }

    @Test("Signal can return on its own without a phantom squeeze")
    func signalReturns() async throws {
        let ear = FakeEar()
        let watcher = watcher(ear, check: .measured)
        var pressed = false
        watcher.start { if watcher.isSqueezed { pressed = true } }
        defer { watcher.stop() }
        await wait { ear.isListening }
        ear.hear(Array(repeating: SoundLevels.silence, count: 220))
        await wait { watcher.state == .noSignal }
        try #require(watcher.state == .noSignal)
        ear.hear(Array(repeating: Float(-82), count: 30))
        await wait { watcher.state == .unsure }
        #expect(watcher.state == .unsure)
        #expect(!pressed)
        var voice = MadeUpSound()
        voice.talk(words: 1, at: -32, room: -55)
        ear.hear(voice)
        await wait { watcher.isSqueezed }
        #expect(watcher.state == .connected)
        #expect(pressed)
        watcher.refresh()
        #expect(watcher.isSqueezed)
        #expect(ear.isListening)
        #expect(ear.opened.count == 1)
    }

    @Test("On an adapter it knows, it hears the Ting come and go without a squeeze")
    func comesAndGoes() async throws {
        let ear = FakeEar()
        let watcher = watcher(ear, check: try taughtCheck())
        watcher.start {}
        await wait { ear.isListening }
        await rest(ear, at: -76) { watcher.state == .adapterEmpty }
        #expect(watcher.state == .adapterEmpty)
        await rest(ear, at: -84) { watcher.state == .connected }
        #expect(watcher.state == .connected)
        await rest(ear, at: -76) { watcher.state != .connected }
        #expect(watcher.state == .adapterEmpty)
        watcher.stop()
    }

    @Test("On an adapter it doesn't know, silence proves nothing")
    func neverGuesses() async {
        let ear = FakeEar()
        let watcher = watcher(ear, check: .measured)
        watcher.start {}
        await wait { ear.isListening }
        await rest(ear, at: -84) { watcher.state != .unsure }
        #expect(watcher.state == .unsure)
        watcher.stop()
    }
}

@MainActor
@Suite("Watching a real Ting's handle")
struct RealHandleWatchingTests {
    /// The levels of a real recording, straight into the watcher.
    private final class LevelEar: SoundListening, @unchecked Sendable {
        private let lock = NSLock()
        private var sound = HeardSound()
        private var isOpen = false
        var isListening: Bool { lock.withLock { isOpen } }
        private var consumed = 0
        var readCount: Int { lock.withLock { consumed } }
        var heard: HeardSound {
            lock.withLock {
                consumed = sound.total
                return sound
            }
        }
        func hear(_ real: RealHandle) { lock.withLock { sound.add(levels: real.steps, hiss: real.hiss) } }
        func requestAccess() async -> Bool { true }
        func start(_ device: AudioDevice) async -> Bool {
            lock.withLock { isOpen = true }
            return true
        }
        func stop() {}
        func forget() { lock.withLock { sound.forget() } }
    }

    @Test("The first squeeze connects before release even with one level per callback")
    func firstSqueeze() async throws {
        let ear = LevelEar()
        let adapter = AudioDevice(object: 7, uid: "usb-1", name: "USB Audio Device", model: RestingCheck.measured.model)
        let watcher = TingWatcher(devices: { [adapter] }, ear: ear, pause: .milliseconds(2))
        var changes: [Bool] = []
        watcher.start {
            if watcher.isSqueezed != (changes.last ?? false) { changes.append(watcher.isSqueezed) }
        }
        defer { watcher.stop() }
        for _ in 0..<500 where !ear.isListening { try await Task.sleep(for: .milliseconds(2)) }
        try #require(ear.isListening)
        // Split the opening hiss across reads, as with 512-frame USB buffers.
        let opening = RealHandle.hellos[240..<285]
        for i in opening.steps.indices {
            ear.hear(opening[i..<(i + 1)])
            for _ in 0..<500 where ear.readCount <= i { try await Task.sleep(for: .milliseconds(1)) }
            try #require(ear.readCount == i + 1)
        }
        #expect(watcher.state == .connected)
        #expect(changes == [true])
        ear.hear(RealHandle.hellos[285..<560])
        for _ in 0..<500 where ear.readCount < 320 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(changes == [true, false])
    }

    @Test("A squeeze after a let-go nobody heard is told as a let-go and a squeeze")
    func again() async {
        let ear = LevelEar()
        let adapter = AudioDevice(object: 7, uid: "usb-1", name: "USB Audio Device", model: "USB Audio Device:0D8C:0014")
        let watcher = TingWatcher(devices: { [adapter] }, ear: ear, check: nil, pause: .milliseconds(5))
        var told: [Bool] = []
        watcher.start { if told.last != watcher.isSqueezed { told.append(watcher.isSqueezed) } }
        func wait(for condition: () -> Bool) async {
            for _ in 0..<600 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        }
        func hear(_ sound: RealHandle) async {
            // A tenth of a second at a time, quicker than life.
            for start in stride(from: 0, to: sound.steps.count, by: 10) {
                ear.hear(sound[start..<min(start + 10, sound.steps.count)])
                try? await Task.sleep(for: .milliseconds(7))
            }
        }
        await wait { ear.isListening }
        await hear(RealHandle.hellos[0..<600])
        await wait { watcher.state == .connected }
        #expect(watcher.state == .connected)
        told = [watcher.isSqueezed]
        await hear(RealHandle.hellos[600..<960] + RealHandle(silent: 100) + RealHandle.hellos[200..<300])
        await wait { told.count >= 4 }
        #expect(told == [false, true, false, true])
        watcher.stop()
    }

    @Test("Found in the middle of a word, it still knows silence, and hears the let-go")
    func foundWhileTalking() async {
        let ear = LevelEar()
        let adapter = AudioDevice(object: 7, uid: "usb-1", name: "USB Audio Device", model: "USB Audio Device:0D8C:0014")
        let watcher = TingWatcher(devices: { [adapter] }, ear: ear, check: nil, pause: .milliseconds(5))
        var told: [Bool] = []
        watcher.start { if told.last != watcher.isSqueezed { told.append(watcher.isSqueezed) } }
        for _ in 0..<600 where !ear.isListening { try? await Task.sleep(for: .milliseconds(5)) }
        // All of it at once up to somewhere in the first hello, then the rest.
        ear.hear(RealHandle.hellos[0..<400])
        for _ in 0..<600 where watcher.state != .connected { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(watcher.state == .connected)
        for start in stride(from: 400, to: 1080, by: 10) {
            ear.hear(RealHandle.hellos[start..<start + 10])
            try? await Task.sleep(for: .milliseconds(7))
        }
        for _ in 0..<200 where told.count < 3 { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(told.suffix(2) == [true, false] && !watcher.isSqueezed, "\(told)")
        watcher.stop()
    }
}
