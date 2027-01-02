import Dispatch
import Foundation
import Synchronization
import Testing

@testable import RotaryCore

/// The menu opens and closes the meter, and may close it at any point while it
/// is still opening. No real microphone is asked for or opened.
@Suite("Handset level meter", .timeLimit(.minutes(1)))
struct HandsetLevelMeterTests {
    @Test("Closing the menu during the permission prompt leaves the microphone off")
    func closedWhileAsking() async {
        let access = Gate()
        let microphone = FakeMicrophone()
        let meter = makeMeter(microphone, access: access)

        let opening = Task { await meter.start(deviceNamed: "POP Phone") }
        await access.waitUntilReached()
        meter.stop()
        access.open()
        await opening.value
        await microphone.settle()

        #expect(microphone.timesStarted == 0)
        #expect(!microphone.isRunning)
        #expect(meter.state == .stopped)
    }

    @Test("Closing the menu while the microphone starts leaves it off, and it opens again")
    func closedWhileStarting() async {
        let microphone = FakeMicrophone()
        let meter = makeMeter(microphone)

        microphone.holdStart()
        await meter.start(deviceNamed: "POP Phone")
        await microphone.waitUntilStarting()
        meter.stop()
        microphone.releaseStart()
        await microphone.settle()
        #expect(!microphone.isRunning)
        #expect(meter.state == .stopped)

        await meter.start(deviceNamed: "POP Phone")
        await microphone.settle()
        #expect(microphone.isRunning)
        #expect(meter.state == .running)
    }

    @Test("Opening the menu again during the permission prompt starts the microphone once")
    func reopenedWhileAsking() async {
        let access = Gate()
        let microphone = FakeMicrophone()
        let meter = makeMeter(microphone, access: access)

        let first = Task { await meter.start(deviceNamed: "POP Phone") }
        await access.waitUntilReached()
        meter.stop()
        let second = Task { await meter.start(deviceNamed: "POP Phone") }
        await access.waitUntilReached(times: 2)
        access.open()
        await first.value
        await second.value
        await microphone.settle()
        #expect(microphone.timesStarted == 1)
        #expect(meter.state == .running)

        meter.stop()
        await microphone.settle()
        #expect(!microphone.isRunning)
        #expect(meter.state == .stopped)
    }

    @Test("Refusing access after the menu closed doesn’t change the closed meter")
    func refusedAfterClosing() async {
        let access = Gate(answer: false)
        let meter = makeMeter(FakeMicrophone(), access: access)

        let opening = Task { await meter.start(deviceNamed: "POP Phone") }
        await access.waitUntilReached()
        meter.stop()
        access.open()
        await opening.value

        #expect(meter.state == .stopped)
    }

    @Test("A menu that closed before the meter got going opens nothing")
    func cancelledBeforeStarting() async {
        let microphone = FakeMicrophone()
        let meter = makeMeter(microphone)

        let opening = Task {
            // Only go on once the menu has closed.
            while !Task.isCancelled { await Task.yield() }
            await meter.start(deviceNamed: "POP Phone")
        }
        opening.cancel()
        meter.stop()
        await opening.value
        await microphone.settle()

        #expect(microphone.timesStarted == 0)
        #expect(meter.state == .stopped)
    }

    private func makeMeter(_ microphone: FakeMicrophone, access: Gate? = nil) -> HandsetLevelMeter {
        HandsetLevelMeter(
            askForAccess: { await access?.pass() ?? true },
            openCapture: { _, _, queue in
                microphone.use(queue)
                return microphone
            })
    }
}

/// Waits for something that should happen at once, and fails the test rather
/// than hang when it doesn’t.
private func wait(_ what: Comment, until isDone: () -> Bool) async {
    let deadline = ContinuousClock.now + .seconds(2)
    while !isDone() {
        guard ContinuousClock.now < deadline else {
            Issue.record("Never got to: \(what)")
            return
        }
        try? await Task.sleep(for: .milliseconds(1))
    }
}

/// The permission prompt: holds everyone who asks until it is answered.
private final class Gate: Sendable {
    private let answer: Bool
    private let state = Mutex<(isOpen: Bool, reached: Int)>((false, 0))

    init(answer: Bool = true) {
        self.answer = answer
    }

    func pass() async -> Bool {
        state.withLock { $0.reached += 1 }
        while !state.withLock({ $0.isOpen }) { try? await Task.sleep(for: .milliseconds(1)) }
        return answer
    }

    func open() {
        state.withLock { $0.isOpen = true }
    }

    func waitUntilReached(times: Int = 1) async {
        await wait("asked for access") { state.withLock { $0.reached } >= times }
    }
}

/// Stands in for the capture session, and can be slow to start like a real one.
private final class FakeMicrophone: HandsetCapture {
    private struct State {
        var isRunning = false
        var isStarting = false
        var isHeld = false
        var timesStarted = 0
        var queue: DispatchQueue?
    }
    private let state = Mutex(State())

    var isRunning: Bool { state.withLock { $0.isRunning } }
    var timesStarted: Int { state.withLock { $0.timesStarted } }

    func startRunning() {
        state.withLock {
            $0.isStarting = true
            $0.timesStarted += 1
        }
        while state.withLock({ $0.isHeld }) { usleep(1000) }
        state.withLock {
            $0.isStarting = false
            $0.isRunning = true
        }
    }

    func stopRunning() {
        state.withLock { $0.isRunning = false }
    }

    func holdStart() { state.withLock { $0.isHeld = true } }
    func releaseStart() { state.withLock { $0.isHeld = false } }
    func use(_ queue: DispatchQueue) { state.withLock { $0.queue = queue } }

    func waitUntilStarting() async {
        await wait("starting the microphone") { state.withLock { $0.isStarting } }
    }

    /// Returns once everything the meter has asked of the microphone is done.
    func settle() async {
        guard let queue = state.withLock({ $0.queue }) else { return }
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }
}
