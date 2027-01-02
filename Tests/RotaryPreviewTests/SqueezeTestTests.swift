import Foundation
import RotaryCore
import Testing

@testable import RotaryPreview
@testable import RotaryUI

/// No POP Phone at all.
private final class NoPhone: PopPhoneMonitoring, @unchecked Sendable {
    func start(onChange: @escaping @Sendable (PopPhoneState) -> Void) {}
    func stop() {}
}

/// Keys that go nowhere.
@MainActor
private final class NoKeys: KeyPressing {
    let isAllowed = true
    func askForPermission() {}
    func press(_ chord: KeyChord) {}
    func release() {}
    func tap(_ chord: KeyChord) {}
}

@MainActor
@Suite("The squeeze test", .timeLimit(.minutes(1)))
struct SqueezeTestTests {
    private let library = URL.temporaryDirectory.appending(path: "squeezes-\(UUID().uuidString)")
    private let tape = SqueezeTape()

    private func makeTest(_ steps: [SqueezeTestStep] = SqueezeTestStep.all, scale: Double = 0.01) -> SqueezeTest {
        SqueezeTest(steps: steps, tape: tape, library: library, watchesSound: false, scale: scale)
    }

    private func wait(for condition: () -> Bool) async -> Bool {
        for _ in 0..<8000 where !condition() && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        return condition()
    }

    private func events(_ test: SqueezeTest) throws -> [SqueezeTape.Event] {
        let file = try #require(test.folder).appending(path: SqueezeTape.events)
        return try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            .map { try JSONDecoder().decode(SqueezeTape.Event.self, from: Data($0.utf8)) }
    }

    private let short = ["one", "two"].map {
        SqueezeTestStep(id: $0, title: $0, instruction: "", squeezes: [(1, 1), (1, 1)])
    }

    @Test("It takes less than five minutes, and every squeeze is let go of")
    func length() {
        let all = SqueezeTestStep.all
        let seconds = all.reduce(0) { $0 + $1.length + SqueezeTestStep.leadIn + SqueezeTestStep.review }
        #expect(seconds < 285, "that leaves some to start the music")
        #expect(Set(all.map(\.id)).count == all.count)
        for step in all {
            let moves = step.cues.map(\.move).filter { $0 == .squeeze || $0 == .letGo }
            #expect(moves == (0..<moves.count).map { $0.isMultiple(of: 2) ? .squeeze : .letGo })
            #expect(step.cues.allSatisfy { $0.at < step.length })
        }
    }

    @Test("Every prompt is written down, next to what Rotary heard")
    func prompts() async throws {
        let test = makeTest(short, scale: 0.05)
        test.start()
        var seen = SqueezeTestStep.Move?.none
        while test.isRunning, !Task.isCancelled {
            if test.move != seen {
                seen = test.move
                // The second step goes unheard.
                if test.position == 0 { test.handle(isSqueezed: seen == .squeeze) }
            }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(test.outcomes.map(\.heard) == [2, 0])
        let prompts = try events(test).filter { $0.kind == "prompt" }
        #expect(prompts.map(\.value) == Array(repeating: ["squeeze", "letGo"], count: 4).flatMap { $0 })
        #expect(prompts.map(\.step) == Array(repeating: "one", count: 4) + Array(repeating: "two", count: 4))
        #expect(zip(prompts, prompts.dropFirst()).allSatisfy { $0.t < $1.t })
    }

    @Test("A step can be marked, done again and skipped, and the test stopped early")
    func buttons() async throws {
        let test = makeTest(short, scale: 0.05)
        test.start()
        #expect(await wait { test.stage == .moving })
        test.markWrong()
        test.again()
        #expect(await wait { test.stage == .leadIn })
        #expect(!test.isWrong && test.position == 0)
        #expect(await wait { test.stage == .review })
        test.markWrong()
        #expect(test.outcomes.map(\.wentWrong) == [true])
        test.skip()
        #expect(await wait { test.position == 1 })
        test.skip()
        #expect(await wait { test.stage == .finished })
        #expect(test.outcomes.map(\.isSkipped) == [false, true])
        let said = try events(test).filter { $0.kind == "person" }.map(\.value)
        #expect(said == ["that went wrong", "do it again", "that went wrong", "skipped"])

        let other = makeTest(short)
        // Folders are named by the second.
        try await Task.sleep(for: .seconds(1.1))
        other.start()
        other.finish()
        #expect(other.stage == .finished)
        #expect(try events(other).last?.value == "stopped early")
    }

    @Test("It waits for the music, which can be left out")
    func music() async {
        let steps = [short[0], SqueezeTestStep(id: "music", title: "", instruction: "", squeezes: [(1, 1)], needsMusic: true)]
        for isPlaying in [true, false] {
            let test = makeTest(steps)
            test.start()
            #expect(await wait { test.stage == .music })
            if isPlaying { test.musicIsPlaying() } else { test.skip() }
            #expect(await wait { test.stage == .finished })
            #expect(test.outcomes.count == (isPlaying ? 2 : 1))
        }
    }

    @Test("The sound is kept as it was, and only during a test")
    func sound() throws {
        let folder = library.appending(path: "tape")
        tape.add([9, 9], 2, 48000)
        try tape.begin(in: folder)
        tape.add([0.1, 0.2, 0.3, 0.4], 2, 48000)
        tape.add([0.5, 0.6], 2, 48000)
        tape.end()
        tape.add([9, 9], 2, 48000)
        let data = try Data(contentsOf: folder.appending(path: SqueezeTape.sound))
        #expect(data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } == [0.1, 0.2, 0.3, 0.4, 0.5, 0.6])
        let pieces = try String(contentsOf: folder.appending(path: SqueezeTape.pieces), encoding: .utf8)
            .split(separator: "\n").map { try JSONDecoder().decode(SqueezeTape.Piece.self, from: Data($0.utf8)) }
        #expect(pieces.map(\.frame) == [0, 2])
        #expect(pieces.map(\.frames) == [2, 1])
    }

    @Test("Rotary's own detector and keys are what is written down")
    func live() async throws {
        let suite = "RotaryPreviewTests.squeezes"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(ChosenDevice.ting.rawValue, forKey: "device")
        defer { defaults.removePersistentDomain(forName: suite) }
        let ting = PreviewTing(devices: { [] }, speed: 3)
        let test = SqueezeTest(
            steps: [SqueezeTestStep(id: "only", title: "", instruction: "", squeezes: [(6, 6)])], tape: tape,
            library: library, watchesSound: false)
        let session = PreviewSession(
            defaults: defaults, phone: PreviewPhone(real: NoPhone()), ting: ting, test: TingTest(devices: { [] }), tape: tape,
            squeezes: test, keys: NoKeys())
        await session.model.start()
        session.openSqueezes()
        test.start()
        #expect(test.problem != nil && !test.isRunning, "there is no adapter")
        session.isAdapterPluggedIn = true
        test.start()
        #expect(test.isRunning)
        #expect(await wait { test.move == .squeeze })
        // The first only tells Rotary that the Ting is there.
        session.sayHello()
        #expect(await wait { session.model.isConnected })
        session.sayHello()
        _ = await wait { test.isHeard }
        #expect(test.isHeard)
        test.finish()
        let heard = try events(test).filter { $0.kind == "rotary" }.compactMap(\.value)
        #expect(heard.contains { $0.hasSuffix("squeezed") }, "\(heard)")
        session.stop()
    }
}
