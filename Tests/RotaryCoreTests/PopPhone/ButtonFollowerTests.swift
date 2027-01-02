import Foundation
import Testing

@testable import RotaryCore

@Suite("Following the POP Phone's button, on the real one's levels")
struct ButtonFollowerTests {
    /// Plays the levels, with Karabiner's word of each press as late as given.
    /// - Returns: When each hold was seen to begin and end.
    private func follow(_ levels: [Float], _ presses: [(Int, Int)], late: Int = 10) -> [(Int, Int)] {
        var follower = ButtonFollower()
        var holds: [(Int, Int)] = []
        var began = 0
        for (step, level) in levels.enumerated() {
            follower.hear([level])
            if holds.count < presses.count, began > 0, !follower.isHeld {
                holds.append((began, step))
                began = 0
            }
            if presses.contains(where: { $0.0 + late == step }) {
                follower.press()
                began = step
            }
        }
        #expect(!follower.isHeld && began == 0, "nothing is left held")
        return holds
    }

    private func check(_ levels: [Float], _ presses: [(Int, Int)], late: Int) {
        let holds = follow(levels, presses, late: late)
        #expect(holds.count == presses.count)
        for (hold, press) in zip(holds, presses) {
            // At once, or as soon as there was word of the press.
            #expect(abs(hold.1 - max(press.1, press.0 + late + 1)) <= 3, "\(hold) for \(press), \(late) late")
        }
    }

    @Test("Every press ends when the button is let go, however late word of it comes", arguments: [0, 4, 7, 10, 15, 25])
    func real(late: Int) {
        check(RealPopPhone.quick, RealPopPhone.quickPresses, late: late)
        check(RealPopPhone.held, RealPopPhone.holds, late: late)
        check(RealPopPhone.heldWhileTalking, RealPopPhone.holdsWhileTalking, late: late)
    }

    @Test("If the click of letting go is missed, the microphone coming back ends it")
    func missed() {
        var levels = RealPopPhone.held
        for (_, out) in RealPopPhone.holds {
            // As if the button had come up softly.
            for step in (out - 4)..<(out + 30) { levels[step] = -77 }
        }
        let holds = follow(levels, RealPopPhone.holds)
        #expect(holds.count == 3)
        for (hold, press) in zip(holds, RealPopPhone.holds) {
            #expect(hold.1 >= press.1 - 4 && hold.1 < press.1 + 90, "\(hold) for \(press)")
        }
    }

    @Test("Talking is never a press, and doesn't end the next hold")
    func talking() {
        var follower = ButtonFollower()
        follower.hear(RealPopPhone.talking)
        #expect(!follower.isHeld)
        let start = RealPopPhone.talking.count
        let levels = RealPopPhone.talking + RealPopPhone.held
        check(levels, RealPopPhone.holds.map { ($0.0 + start, $0.1 + start) }, late: 10)
    }

    @Test("A hold that never ends is given up on")
    func forever() {
        var follower = ButtonFollower()
        follower.press()
        follower.hear(repeatElement(-89, count: ButtonFollower.longestHold - 1))
        #expect(follower.isHeld)
        follower.hear([-89, -89])
        #expect(!follower.isHeld)
    }
}

@MainActor
@Suite("Listening for the POP Phone's button")
struct ButtonHoldWatcherTests {
    private let phone = AudioDevice(uid: "phone", name: PopPhoneIdentifier.audioDeviceName, model: "POP:2D1D:000F")

    private func wait(for condition: () -> Bool) async -> Bool {
        for _ in 0..<4000 where !condition() { try? await Task.sleep(for: .milliseconds(1)) }
        return condition()
    }

    private func begin(_ ear: FakeEar, _ onChange: @escaping @MainActor () -> Void = {}) async -> ButtonHoldWatcher {
        let watcher = ButtonHoldWatcher(devices: { [phone] in [phone] }, ear: ear, pause: .milliseconds(2))
        watcher.start(onChange: onChange)
        _ = await wait { ear.isListening }
        return watcher
    }

    @Test("It ends with the click, and says so once each way")
    func hold() async {
        let ear = FakeEar()
        var changes: [Bool] = []
        var watcher: ButtonHoldWatcher?
        watcher = await begin(ear) { changes.append(watcher?.isHeld ?? false) }
        let levels = RealPopPhone.held
        ear.hear(levels[0..<83])
        #expect(await wait { watcher?.isHearing == true })
        watcher?.press()
        ear.hear(levels[83..<120])
        try? await Task.sleep(for: .milliseconds(30))
        #expect(watcher?.isHeld == true)
        ear.hear(levels[120..<470])
        #expect(await wait { watcher?.isHeld == false })
        #expect(changes == [true, false])
        watcher?.stop()
        #expect(!ear.isListening)
    }

    @Test("Without the microphone a press is a quick one, so nothing stays held")
    func notAllowed() async {
        let watcher = ButtonHoldWatcher(devices: { [phone] in [phone] }, ear: FakeEar(isAllowed: false))
        watcher.start {}
        watcher.press()
        #expect(watcher.isHeld)
        #expect(await wait { !watcher.isHeld })
        watcher.stop()
    }

    @Test("If the sound stops while it is held, it is let go of")
    func soundStops() async {
        let ear = FakeEar()
        let watcher = await begin(ear)
        ear.hear(RealPopPhone.held[0..<200])
        #expect(await wait { watcher.isHearing })
        watcher.press()
        #expect(watcher.isHeld)
        #expect(await wait { !watcher.isHeld })
        watcher.stop()
    }

    @Test("The phone's own word counts once it has come late enough to be true")
    func signalled() async throws {
        let ear = FakeEar()
        let watcher = await begin(ear)
        ear.hear(RealPopPhone.held[0..<200])
        #expect(await wait { watcher.isHearing })
        watcher.press()
        watcher.letGoSignalled()
        #expect(watcher.isHeld, "some buttons say so at once, whatever happens")
        for _ in 0..<7 {
            try await Task.sleep(for: .milliseconds(100))
            ear.hear(repeatElement(Float(-89), count: 10))
        }
        #expect(watcher.isHeld)
        watcher.letGoSignalled()
        #expect(!watcher.isHeld)
        watcher.press()
        watcher.letGoSignalled()
        #expect(!watcher.isHeld, "from then on it is believed at once")
        watcher.stop()
    }

    @Test("Pressing again ends a hold whose end was missed")
    func again() async {
        let ear = FakeEar()
        var changes = 0
        let watcher = await begin(ear) { changes += 1 }
        ear.hear(RealPopPhone.held[0..<200])
        #expect(await wait { watcher.isHearing })
        watcher.press()
        watcher.press()
        #expect(watcher.isHeld && changes == 3)
        watcher.stop()
        #expect(!watcher.isHeld)
    }
}
