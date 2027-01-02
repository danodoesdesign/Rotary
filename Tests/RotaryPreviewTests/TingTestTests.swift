import Foundation
import RotaryCore
import Testing

@testable import RotaryPreview

@MainActor
@Suite("The guided Ting test, rehearsed on made-up sound", .timeLimit(.minutes(1)))
struct TingTestTests {
    private func titles(_ bench: Bench) -> [String] {
        bench.test.result?.findings.map(\.title) ?? []
    }

    private func steps(_ ids: String...) -> [TingTestStep] {
        TingTestStep.all.filter { ids.contains($0.id) }
    }

    @Test("Following every step finds out everything and saves it")
    func wholeTest() async throws {
        let bench = Bench(keepsSound: true)
        await bench.follow()
        let result = try #require(bench.test.result)
        #expect(bench.test.stage == .finished)
        #expect(!bench.ear.isOpen, "the microphone is off once the test is over")

        #expect(result.adapter == PretendTing.adapter)
        #expect(result.before == bench.others)
        #expect(result.seen.map(\.step) == TingTestStep.all.map(\.id))
        #expect(result.seen.first?.devices == [])
        #expect(result.seen.last?.devices == [])
        #expect(result.records.map(\.step) == TingTestStep.all.filter { $0.listening != .nothing }.map(\.id))
        #expect(result.record("hello")?.squeezes == 3)
        #expect(result.record("released")?.squeezes == 0, "that squeeze was over before the listening began")
        #expect(result.record("released")?.earlierSqueezes == 1)
        for record in result.records where record.step.hasPrefix("empty-") || record.step.hasPrefix("ting-") {
            let level = try #require(record.restingLevel)
            #expect(abs(level - (record.step.hasPrefix("empty-") ? -76 : -84)) < 1, "\(record.step) rests at \(level)")
            #expect(record.prints.count >= 9)
        }

        #expect(result.tellsEmptyApart)
        #expect(result.readings.count == 9)
        #expect(result.asleep == .pluggedIn)
        #expect(result.findings.map(\.kind) == [.good, .good, .good, .good, .good])

        // What was saved says the same, and that none of it was real.
        let folder = try #require(bench.test.folder)
        let report = try String(contentsOf: folder.appending(path: "report.md"), encoding: .utf8)
        #expect(report.contains("made-up sound, not a real Ting"))
        #expect(report.contains("Rotary heard all three hellos"))
        #expect(report.contains("- Take the adapter out: nothing new"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let saved = try decoder.decode(
            TingTestResult.self, from: Data(contentsOf: folder.appending(path: "results.json")))
        #expect(saved.records == result.records)
        #expect(saved.check == result.check)

        // The sound is there until it is thrown away.
        let sounds = folder.appending(path: "Sound")
        #expect(try FileManager.default.contentsOfDirectory(atPath: sounds.path).count == result.records.count)
        #expect(bench.test.hasSound)
        bench.test.deleteSound()
        #expect(!FileManager.default.fileExists(atPath: sounds.path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "results.json").path))
    }

    @Test("An adapter that sounds the same empty is not relied on")
    func soundsTheSame() async throws {
        let bench = Bench(
            emptyLevel: -84,
            steps: TingTestStep.all.filter { !["held", "asleep"].contains($0.id) && !$0.id.hasPrefix("effect-") })
        await bench.follow()
        let result = try #require(bench.test.result)
        #expect(result.check != nil)
        #expect(!result.tellsEmptyApart)
        #expect(titles(bench).last == "An empty adapter sounds much the same")
        #expect(titles(bench).contains("Rotary heard all three hellos"))
    }

    @Test("Without the microphone it stops and says so")
    func notAllowed() async {
        let bench = Bench(isAllowed: false)
        await bench.follow()
        #expect(bench.test.stage == .notAllowed)
        #expect(bench.ear.timesOpened == 0)
    }

    @Test("It does not start until the adapter is out")
    func adapterStillIn() async {
        let bench = Bench()
        bench.ting.isAdapterIn = true
        bench.test.start()
        await bench.wait { bench.test.stage == .asking }
        bench.test.done()
        await bench.wait { bench.test.problem != nil }
        #expect(bench.test.problem == "Your Mac still sees “Pretend adapter”. Unplug it to carry on.")
        #expect(bench.test.position == 0)
        bench.ting.isAdapterIn = false
        bench.test.done()
        #expect(await bench.wait { bench.test.position == 1 })
        #expect(bench.test.problem == nil)
        bench.test.stop()
    }

    @Test("Nothing new on the Mac ends the test early")
    func nothingAppears() async {
        let bench = Bench()
        (bench.empty, bench.full) = ([], [])
        bench.test.start()
        for position in 0...2 {
            await bench.wait { bench.test.position == position && bench.test.stage == .asking }
            bench.test.done()
        }
        #expect(await bench.wait { bench.test.stage == .finished })
        #expect(titles(bench) == ["Your Mac saw nothing new"])
        #expect(bench.ear.timesOpened == 0)
    }

    @Test("An adapter with no microphone is found out, not waited for")
    func cannotHear() async {
        let bench = Bench()
        let speaker = AudioDevice(uid: "a", name: "Headphone Adapter", model: "Adapter:05AC:110A", inputChannels: 0)
        (bench.empty, bench.full) = ([speaker], [speaker])
        await bench.follow()
        #expect(bench.test.stage == .finished)
        #expect(titles(bench).last == "This adapter can’t hear the Ting")
        #expect(bench.ear.timesOpened == 0)
    }

    @Test("An adapter that won’t open is found out")
    func willNotOpen() async {
        let bench = Bench(opens: false)
        await bench.follow()
        #expect(bench.test.stage == .finished)
        #expect(titles(bench).last == "Your Mac couldn’t open the adapter")
    }

    @Test("An adapter that only shows up with the Ting in it says so itself")
    func appearsWithTing() async throws {
        let bench = Bench()
        bench.empty = []
        bench.test.start()
        await bench.wait { bench.test.stage == .asking }
        bench.test.done()
        await bench.wait { bench.test.step.id == "empty-1" }
        bench.ting.isAdapterIn = true
        bench.test.done()
        await bench.wait { bench.test.step.id == "ting-1" }
        var done = 0
        while bench.test.isRunning, !Task.isCancelled {
            if bench.test.position != done {
                done = bench.test.position
                await bench.act(on: bench.test.step)
            }
            try await Task.sleep(for: .milliseconds(1))
        }
        let result = try #require(bench.test.result)
        #expect(result.appearsWithTing)
        #expect(!result.seen.contains { $0.step == "empty-2" }, "there is nothing to pull the Ting out of")
        #expect(titles(bench).last == "The adapter comes and goes with the Ting")
        #expect(titles(bench).contains("Rotary heard all three hellos"))
    }

    @Test("An adapter that gains a microphone with the Ting is opened then")
    func gainsMicrophone() async throws {
        let bench = Bench()
        bench.empty[0].inputChannels = 0
        await bench.follow()
        let result = try #require(bench.test.result)
        #expect(result.adapter?.inputChannels == 1)
        #expect(result.isSeenByMac)
        #expect(result.record("hello")?.squeezes == 3)
        #expect(titles(bench).last == "Your Mac sees the Ting go in and out")
        #expect(bench.ear.timesOpened == 4)
    }

    @Test("Headphones that turn up meanwhile are not taken for the adapter")
    func headphones() async {
        let bench = Bench()
        bench.test.start()
        await bench.wait { bench.test.stage == .asking }
        bench.test.done()
        await bench.wait { bench.test.step.id == "empty-1" }
        bench.others.append(AudioDevice(uid: "ears", name: "Headphones", model: "Headphones", isUSB: false))
        try? await Task.sleep(for: .milliseconds(80))
        #expect(bench.test.adapter == nil)
        bench.ting.isAdapterIn = true
        #expect(await bench.wait { bench.test.adapter != nil })
        #expect(bench.test.adapter?.name == "Pretend adapter")
        bench.test.stop()
    }

    @Test("Pulling out the adapter by mistake is put right")
    func wrongPlug() async {
        let bench = Bench(steps: steps("adapter-out", "empty-1", "ting-1", "released", "empty-2"))
        await bench.follow(until: "empty-2")
        #expect(bench.test.step.id == "empty-2")
        bench.ting.isAdapterIn = false
        await bench.wait { bench.test.problem != nil }
        #expect(bench.test.problem == "That was the adapter. Put it back in your Mac.")
        #expect(!bench.ear.isOpen)
        bench.ting.isAdapterIn = true
        #expect(await bench.wait { bench.test.problem == nil && bench.ear.isOpen })
        #expect(bench.test.stage == .asking)
        bench.ting.isTingIn = false
        await bench.wait { !bench.ting.isBusy }
        bench.test.done()
        #expect(await bench.wait { bench.test.stage == .finished })
        #expect(bench.test.result?.record("empty-2")?.prints.isEmpty == false)
    }

    @Test("A step can be done again or skipped")
    func againAndSkip() async {
        let bench = Bench(steps: steps("adapter-out", "empty-1", "ting-1", "released", "hello"))
        await bench.follow(until: "released")
        bench.ting.squeeze(saying: 1)
        await bench.wait { !bench.ting.isBusy }
        bench.test.again()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(bench.test.step.id == "released")
        #expect(bench.test.stage == .asking)
        bench.test.done()
        #expect(await bench.wait { bench.test.step.id == "hello" })
        bench.test.skip()
        #expect(await bench.wait { bench.test.stage == .finished })
        #expect(bench.test.result?.records.map(\.step) == ["empty-1", "ting-1", "released"])
        #expect(bench.test.result?.record("released")?.earlierSqueezes == 0, "the first go does not count")
    }

    @Test("Moving on before three hellos counts the ones it heard")
    func movesOn() async {
        let bench = Bench(steps: steps("adapter-out", "empty-1", "ting-1", "released", "hello"))
        await bench.follow(until: "hello")
        bench.ting.squeeze()
        await bench.wait { bench.test.squeezes == 1 }
        bench.test.done()
        #expect(await bench.wait { bench.test.stage == .finished })
        #expect(titles(bench).contains("Rotary heard 1 of 3 hellos"))
    }

    @Test("Silence where there should be talking is put down to the adapter")
    func nothingComesThrough() async {
        let bench = Bench(steps: steps("adapter-out", "empty-1", "ting-1", "released", "hello"))
        await bench.follow(until: "hello")
        bench.test.done()
        #expect(await bench.wait { bench.test.stage == .finished })
        #expect(titles(bench)[1] == "Nothing came through while you talked")
    }

    @Test("Sound that stops coming is pointed out, and can be left")
    func soundStops() async {
        let bench = Bench(steps: steps("adapter-out", "empty-1", "ting-1", "released", "hello"))
        await bench.follow(until: "hello")
        bench.ear.pretend?.stop()
        #expect(await bench.wait { bench.test.problem != nil })
        #expect(
            bench.test.problem == "No sound is coming from the adapter. Take it out of your Mac and put it back.")
        bench.test.done()
        #expect(await bench.wait { bench.test.stage == .finished })
    }

    @Test("Stopping turns the microphone off, whatever it was doing")
    func stopping() async {
        // While the adapter is still opening…
        let slow = Bench(delay: .milliseconds(60))
        slow.test.start()
        await slow.wait { slow.test.stage == .asking }
        slow.test.done()
        await slow.wait { slow.test.step.id == "empty-1" }
        slow.ting.isAdapterIn = true
        #expect(await slow.wait { slow.ear.timesOpened == 1 })
        slow.test.stop()
        #expect(slow.test.stage == .notStarted)
        #expect(await slow.wait { slow.ear.hasBeenOpen }, "it opens regardless")
        #expect(await slow.wait { !slow.ear.isOpen }, "and is closed again")
        try? await Task.sleep(for: .milliseconds(50))
        #expect(slow.test.stage == .notStarted)

        // …and while it is listening. Then it can start again.
        let bench = Bench()
        await bench.follow(until: "ting-1")
        #expect(bench.ear.isOpen)
        bench.test.stop()
        #expect(!bench.ear.isOpen)
        bench.test.start()
        await bench.wait { bench.test.stage == .asking }
        #expect(bench.test.position == 0)
        #expect(!bench.ear.isOpen)
        bench.test.stop()
    }
}
