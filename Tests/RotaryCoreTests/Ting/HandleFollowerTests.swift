import Testing

@testable import RotaryCore

@Suite("The Ting's handle, by its sound")
struct HandleFollowerTests {
    /// When the handle went down and up, in hundredths of a second.
    private func moves(_ levels: [Float], isKnown: Bool = true, click: Bool = true) -> [Int] {
        var handle = HandleFollower()
        handle.listensForClick = click
        var moves: [Int] = []
        for (index, level) in levels.enumerated() {
            let before = handle.isHeld
            handle.hear([level], restingAt: -84, isKnown: isKnown)
            if handle.isHeld != before { moves.append(index) }
        }
        return moves
    }

    private func moves(_ real: RealHandle, click: Bool = true) -> [Int] {
        var handle = HandleFollower()
        handle.listensForClick = click
        var moves: [Int] = []
        for (index, (step, hiss)) in zip(real.steps, real.hiss).enumerated() {
            let before = handle.isHeld
            handle.hear([step], restingAt: -84, hiss: ([hiss], -90), isKnown: true)
            if handle.isHeld != before { moves.append(index) }
        }
        return moves
    }

    private func isClose(_ moves: [Int], to expected: [Int]) -> Bool {
        moves.count == expected.count && zip(moves, expected).allSatisfy { abs($0 - $1) <= 5 }
    }

    @Test("A real squeeze and release, with nothing said")
    func squeezeAndRelease() {
        #expect(isClose(moves(RealTing.squeezedAndLetGo), to: [213, 331]))
        #expect(isClose(moves(RealTing.squeezedAndLetGo, isKnown: false), to: [226, 331]))
    }

    @Test("A real hello twice over, with pauses, is two squeezes")
    func hellos() {
        #expect(isClose(moves(RealTing.twoHellos), to: [248, 552, 769, 1041]))
    }

    @Test("Without the click, silence lets go: sooner once something was said")
    func silenceAlone() {
        let ends = 3 * SoundLevels.stepsPerSecond
        #expect(isClose(moves(RealTing.squeezedAndLetGo, click: false), to: [213, 320 + ends]))
        #expect(isClose(moves(RealHandle.hellos, click: false).prefix(2) + [], to: [247, 689]))
        // The second hello is let go too near the end of the recording to see.
        #expect(isClose(moves(RealTing.twoHellos, click: false), to: [248, 540 + HandleFollower.pause, 787]))
    }

    @Test("Real effects die away without starting again")
    func effects() {
        #expect(moves(RealTing.effectWithATail).count == 2)
        #expect(moves(RealTing.effectWithALongTail).count == 1, "too long to hear the let-go")
        #expect(moves(RealTing.effectWithALongTail, click: false).count == 2)
    }

    @Test("Held in real silence it stays held, and bumps change nothing")
    func heldInSilence() {
        #expect(isClose(moves(RealTing.heldInSilence), to: [367]))
        #expect(isClose(moves(RealHandle.heldAndBumped), to: [165]), "the bump came first in this one")
    }

    @Test("Real let-gos are heard within a tenth of a second, and pauses end nothing")
    func realLetGo() {
        // The hiss is gone from 539, 1027 and 986.
        #expect(isClose(moves(RealHandle.hellos), to: [247, 543, 768, 1030]))
        #expect(isClose(moves(RealHandle.echo), to: [793, 990]), "however long the echo rings on")
    }

    @Test("A real let-go covered by a long echo isn't heard, so it stays held")
    func covered() {
        #expect(isClose(moves(RealHandle.longEcho), to: [465]))
        let silence = RealHandle(silent: HandleFollower.longSilence)
        #expect(moves(RealHandle.longEcho + silence).count == 2, "until a long silence")
    }

    /// The real squeezes, from the silence before them to where nothing has been
    /// said yet.
    nonisolated private static let squeezes = [
        RealHandle.hellos[200..<285], RealHandle.hellos[720..<808], RealHandle.echo[750..<830],
        RealHandle.longEcho[420..<500],
    ]

    @Test("After a let-go nobody heard, the next real squeeze still counts", arguments: squeezes)
    func squeezedAgain(_ next: RealHandle) {
        // As far as a pause in the first hello, with the handle never let go.
        let start = RealHandle.hellos[0..<440] + RealHandle(silent: 300)
        let moves = moves(start + next)
        #expect(moves.count == 3, "\(moves)")
        // It lets go and is held again a step later.
        #expect(moves.count == 3 && moves[2] == moves[1] + 1 && moves[1] - 740 < 80)
    }

    @Test("Talking on, or a bump, after a pause isn't another squeeze")
    func noOtherSqueeze() {
        let start = RealHandle.hellos[0..<440] + RealHandle(silent: 300)
        // "Hello" twice, once with the echo, and a bump.
        for next in [
            RealHandle.hellos[330..<440], RealHandle.hellos[860..<960], RealHandle.longEcho[540..<690],
            RealHandle.heldAndBumped[100..<300],
        ] {
            #expect(moves(start + next).count == 1)
        }
    }

    @Test("A quick second squeeze counts, though the first still rings")
    func quickly() {
        // From a tenth of a second after the let-go.
        #expect(moves(RealHandle.hellos[0..<548] + RealHandle.hellos[764..<900]).count == 3)
    }

    @Test("A stalled adapter cannot end and restart a squeeze", arguments: [748, 931, 1023, 1062])
    func interrupted(milliseconds: Int) {
        var handle = HandleFollower()
        let start = RealHandle.hellos[0..<280]
        handle.hear(start.steps, restingAt: -84, hiss: (start.hiss, -90), isKnown: true)
        #expect(handle.isHeld)
        handle.missedSound(for: .milliseconds(milliseconds))
        #expect(handle.isHeld)
        // Quiet when the stream comes back must not look like a sudden cut.
        let silence = RealHandle(silent: 16)
        handle.hear(silence.steps, restingAt: -84, hiss: (silence.hiss, -90), isKnown: true)
        #expect(handle.isHeld)
        let release = RealHandle.hellos[510..<560]
        handle.hear(release.steps, restingAt: -84, hiss: (release.hiss, -90), isKnown: true)
        #expect(!handle.isHeld)
    }

    @Test("A loud first squeeze needs a quiet line and steady microphone hiss")
    func loudOpening() {
        func detects(resting: Bool, high: [Float]) -> Bool {
            var handle = HandleFollower()
            if resting {
                let quiet = RealHandle(silent: 10)
                handle.hear(quiet.steps, restingAt: -84, hiss: (quiet.hiss, -90), isKnown: false)
            }
            let loud = Array(repeating: Float(-15), count: high.count)
            handle.hear(loud, restingAt: -84, hiss: (high, -90), isKnown: false)
            return handle.isHeld
        }
        let steady = [Float](repeating: -55, count: 16)
        #expect(detects(resting: true, high: steady))
        #expect(!detects(resting: false, high: steady))
        #expect(!detects(resting: true, high: Array(steady.prefix(9))))
        #expect(!detects(resting: true, high: Array(repeating: [-50, -62], count: 10).flatMap { $0 }))
        #expect(!detects(resting: true, high: Array(repeating: -30, count: 16)))
    }

    @Test("The first squeeze needs continuous evidence across callbacks")
    func interruptedOpening() {
        var handle = HandleFollower()
        let open = [Float](repeating: -33, count: 4)
        handle.hear(open, restingAt: -84, isKnown: false)
        handle.missedSound(for: .milliseconds(748))
        handle.hear(open, restingAt: -84, isKnown: false)
        #expect(!handle.isHeld)
        handle.hear(open, restingAt: -84, isKnown: false)
        #expect(handle.isHeld)
    }

    @Test("A stalled microphone cannot hold a shortcut indefinitely")
    func stalled() {
        var handle = HandleFollower()
        handle.hear(rest + hiss, restingAt: -84, isKnown: true)
        #expect(handle.isHeld)
        handle.missedSound(for: .milliseconds(1250))
        #expect(!handle.isHeld)
    }

    @Test("Sound that drops out isn't a let-go")
    func droppedOut() {
        let gap = RealHandle(silent: 8, at: -140)
        #expect(moves(RealHandle.hellos[0..<270] + gap + RealHandle.hellos[270..<330]).count == 1)
    }

    /// A slow release cuts the last part of the fade. These are synthetic
    /// levels above the resting line, one pair every ten milliseconds.
    private func fade(ending: [(Int, Int)]) -> RealHandle {
        let levels = [(52, 33), (52, 33), (51, 31), (47, 26), (42, 22), (38, 18), (34, 14)] + ending
        return RealHandle(
            steps: levels.map { Float($0.0 - 84) },
            hiss: levels.map { Float($0.1 - 90) })
    }

    @Test("A slow release during a fade ends the hold before the next squeeze", arguments: [3, 14, 24])
    func softRelease(partial: Int) {
        let start = RealHandle.hellos[0..<440] + RealHandle(silent: 100)
        let release = fade(ending: [(32, 12), (partial, 6)]) + RealHandle(silent: 20)
        let next = RealHandle.hellos[200..<300]
        let changes = moves(start + release + next)
        #expect(isClose(changes, to: [247, 552, 616]), "\(changes)")
    }

    @Test("The same fade without the final cut stays held, as does missing sound")
    func slowMute() {
        let start = RealHandle.hellos[0..<440] + RealHandle(silent: 100)
        let pause = fade(ending: [(31, 11), (26, 8), (22, 6), (17, 4), (11, 3), (6, 3)])
        #expect(moves(start + pause + RealHandle(silent: 100)).count == 1)
        let lost = fade(ending: [(32, 12), (16, 5)]) + RealHandle(silent: 10, at: -140)
        #expect(moves(start + lost + RealHandle(silent: 100)).count == 1)
    }

    @Test("Pulling out a real cable is never a squeeze", arguments: RealTing.pulling)
    func pulling(_ levels: [Float]) {
        #expect(moves(levels).isEmpty)
        #expect(moves(levels, isKnown: false).isEmpty)
    }

    @Test("Plugging one in is never a squeeze", arguments: RealTing.plugging)
    func plugging(_ levels: [Float]) {
        #expect(moves(levels, isKnown: false).isEmpty)
    }

    private let rest = [Float](repeating: -84, count: 100)
    private let hiss = [Float](repeating: -33, count: 100)

    private func silence(_ steps: Int) -> [Float] { [Float](repeating: -84, count: steps) }

    @Test("A normal pause in speech isn't letting go", arguments: [true, false])
    func pause(click: Bool) {
        let pause = silence(HandleFollower.pause - 5)
        #expect(moves(rest + hiss + pause + hiss + pause + hiss, click: click).count == 1)
    }

    @Test("Listening for the let-go, only a long silence ends a hold without one")
    func longSilence() {
        #expect(moves(rest + hiss + silence(HandleFollower.longSilence - 5) + hiss).count == 1)
        #expect(moves(rest + hiss + silence(HandleFollower.longSilence + 5)).count == 2)
    }

    @Test("Otherwise there is longer to think before the first word")
    func beforeSpeaking() {
        let opening = [Float](repeating: -33, count: 35)
        #expect(moves(rest + opening + silence(280) + hiss, click: false).count == 1)
        #expect(moves(rest + opening + silence(310), click: false).count == 2)
    }

    @Test("After the safety timeout only another squeeze can start a dictation")
    func longPause() {
        let start = rest + hiss + silence(HandleFollower.longSilence + 100)
        #expect(moves(start + hiss).count == 2)
        #expect(moves(start + hiss, click: false).count == 3)
        let held = RealHandle.hellos[0..<440] + RealHandle(silent: HandleFollower.longSilence + 100)
        #expect(moves(held + RealHandle.hellos[200..<300]).count == 3)
    }

    @Test("A brief pause and two loud sounds during a long hold stay one dictation")
    func longHold() {
        let talking = RealHandle(steps: Array(repeating: -30, count: 3600), hiss: Array(repeating: -56, count: 3600))
        let pause = fade(ending: [(31, 11), (26, 8), (22, 6), (17, 4), (11, 3), (6, 3)]) + RealHandle(silent: 12)
        let resumed = RealHandle.hellos[246..<285]
        let held = RealHandle.hellos[0..<285] + talking + pause + resumed
        #expect(moves(held).count == 1)
        #expect(moves(held + RealHandle.hellos[285..<560]).count == 2)
    }

    @Test("The choice about the click outlives a reset")
    func reset() {
        var handle = HandleFollower()
        handle.listensForClick = false
        handle.reset()
        #expect(!handle.listensForClick)
    }

    @Test("Nothing holds it for ever")
    func forEver() {
        let sound = [Float](repeating: -33, count: HandleFollower.longestHold + 1000)
        #expect(moves(rest + sound).count == 2)
    }
}
