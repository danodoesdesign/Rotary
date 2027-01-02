import Foundation
import RotaryCore

@testable import RotaryPreview

/// A table with a Mac, an adapter and a Ting on it, and somebody who does what
/// the guided test asks. All of it is made up, and so is the sound.
@MainActor
final class Bench {
    let ting: PretendTing
    let test: TingTest
    let library = URL.temporaryDirectory.appending(path: "ting-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// How the Mac lists the adapter, with and without the Ting in it.
    var empty: [AudioDevice] = [PretendTing.adapter]
    var full: [AudioDevice] = [PretendTing.adapter]
    /// Devices that have nothing to do with it.
    var others = [
        AudioDevice(uid: "built-in", name: "MacBook Pro Microphone", model: "Digital Mic", isUSB: false)
    ]
    let ear: BenchEar

    init(
        emptyLevel: Double = -76, isAllowed: Bool = true, opens: Bool = true, delay: Duration = .zero,
        steps: [TingTestStep] = TingTestStep.all, keepsSound: Bool = false
    ) {
        let ting = PretendTing(emptyLevel: emptyLevel)
        self.ting = ting
        let ear = BenchEar(isAllowed: isAllowed, opens: opens, delay: delay)
        self.ear = ear
        let list = DeviceSource()
        test = TingTest(
            steps: steps, devices: { list.devices() },
            ear: { tap in
                ear.pretend = PretendEar(ting, speed: 1000, tap: tap)
                return ear
            },
            library: library, isPretend: true, pause: .milliseconds(2), restScale: 0.0001)
        test.keepsSound = keepsSound
        ting.isTingIn = false
        list.devices = { [weak self] in
            guard let self else { return [] }
            return others + (ting.isAdapterIn ? (ting.isTingIn ? full : empty) : [])
        }
    }

    @MainActor
    private final class DeviceSource {
        var devices: () -> [AudioDevice] = { [] }
    }

    isolated deinit {
        test.stop()
        try? FileManager.default.removeItem(at: library)
    }

    /// Waits up to this many seconds.
    @discardableResult
    func wait(_ seconds: Double = 10, for condition: () -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let end = clock.now + .seconds(seconds)
        while !condition() {
            if clock.now > end || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return true
    }

    /// Does every step in turn, until the test is over or `last` is reached.
    func follow(until last: String? = nil) async {
        test.start()
        _ = await wait { test.isRunning || test.stage == .notAllowed }
        var done = -1
        while test.isRunning, test.step.id != last, !Task.isCancelled {
            if test.position != done {
                done = test.position
                await act(on: test.step)
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Does what one step says.
    func act(on step: TingTestStep) async {
        let position = test.position
        func isStillOn() -> Bool { test.isRunning && test.position == position }
        switch step.id {
        case "adapter-out": (ting.isAdapterIn, ting.isTingIn) = (false, false)
        case "empty-1": ting.isAdapterIn = true
        case "adapter-gone": ting.isAdapterIn = false
        case "released": ting.squeeze(saying: 1)
        case "held": ting.squeeze(saying: 0, silentFor: 30)
        case "asleep": break
        case _ where step.listening != .nothing && step.start == .now:
            // The one held a moment ago is let go of first.
            ting.letGo()
            guard case .squeezes(let count) = step.listening else { return }
            for squeeze in 1...count {
                ting.squeeze()
                await wait { test.squeezes >= squeeze || !isStillOn() }
            }
            return
        case _ where step.id.hasPrefix("empty-"): ting.isTingIn = false
        case _ where step.id.hasPrefix("ting-"): ting.isTingIn = true
        default: break
        }
        guard case .button = step.start else { return }
        if step.id != "held", ting.isAdapterIn, ear.isOpen { await wait { !ting.isBusy } }
        test.done()
    }
}

/// Hears the pretend Ting, unless it is told to misbehave.
final class BenchEar: SoundListening, @unchecked Sendable {
    private let lock = NSLock()
    private let isAllowed: Bool
    private let opens: Bool
    private let delay: Duration
    private var openings = 0
    private var open = false
    private var opened = false
    var pretend: PretendEar?

    init(isAllowed: Bool, opens: Bool, delay: Duration) {
        self.isAllowed = isAllowed
        self.opens = opens
        self.delay = delay
    }

    var isOpen: Bool { lock.withLock { open } }
    /// Whether it ever got as far as being open, however briefly.
    var hasBeenOpen: Bool { lock.withLock { opened } }
    var timesOpened: Int { lock.withLock { openings } }
    var heard: HeardSound { pretend?.heard ?? HeardSound() }

    func requestAccess() async -> Bool { isAllowed }

    func start(_ device: AudioDevice) async -> Bool {
        lock.withLock { openings += 1 }
        // Opening a real device cannot be hurried by cancelling it either.
        await Task.detached { [delay] in try? await Task.sleep(for: delay) }.value
        guard opens, let pretend else { return false }
        lock.withLock { (open, opened) = (true, true) }
        return await pretend.start(device)
    }

    func stop() {
        lock.withLock { open = false }
        pretend?.stop()
    }

    func forget() { pretend?.forget() }
}
