import Foundation
import RotaryCore

/// Everything the guided test found out, as it is saved.
struct TingTestResult: Codable, Equatable, Sendable {
    /// One recording of the adapter's silence, read by a check that was taught
    /// with all the others.
    struct Reading: Codable, Equatable, Sendable {
        var step: String
        var truth: TingTestStep.Side
        var reading: RestingCheck.Reading

        var isRight: Bool { reading.rawValue == truth.rawValue }
    }

    var date = Date.now
    /// Made-up sound, not a real Ting.
    var isPretend = false
    var system = ProcessInfo.processInfo.operatingSystemVersionString
    /// The Mac's sound devices with the adapter out.
    var before: [AudioDevice] = []
    /// What it had gained by the end of each step.
    var seen: [TingTestSighting] = []
    var adapter: AudioDevice?
    /// The adapter only showed up once the Ting was in it.
    var appearsWithTing = false
    var couldNotOpen = false
    var records: [TingTestRecord] = []

    private(set) var check: RestingCheck?
    private(set) var readings: [Reading] = []
    /// How the adapter sounded with the Ting asleep in it.
    private(set) var asleep: RestingCheck.Reading?

    func record(_ step: String) -> TingTestRecord? { records.first { $0.step == step } }

    /// Whether an empty adapter can be told from one with the Ting in it well
    /// enough to act on.
    var tellsEmptyApart: Bool {
        check?.isReliable == true && readings.allSatisfy { $0.isRight || $0.reading == .unsure }
            && readings.count(where: \.isRight) * 2 > readings.count && asleep != .empty
    }

    /// Whether the Mac's own list gave the Ting away each time it went in.
    var isSeenByMac: Bool {
        let sides = [TingTestStep.Side.empty, .pluggedIn].map { side in
            seen.filter { $0.side == side }.map(\.descriptions)
        }
        return sides.allSatisfy { $0.count >= 2 } && !sides[0].contains(where: sides[1].contains)
    }

    /// Learns the difference between empty and plugged in from the records.
    mutating func learn() {
        guard let adapter else { return }
        let steps = TingTestStep.all.filter { $0.side != nil }
        func takes(_ side: TingTestStep.Side, without left: String? = nil) -> [[SoundPrint]] {
            steps.filter { $0.side == side && $0.id != left }.compactMap { record($0.id)?.prints }
        }
        func teach(without left: String? = nil) -> RestingCheck? {
            let resting = steps.filter { $0.side == .pluggedIn }.compactMap { record($0.id)?.restingLevel }.sorted()
            guard !resting.isEmpty else { return nil }
            return RestingCheck(
                empty: takes(.empty, without: left), pluggedIn: takes(.pluggedIn, without: left),
                restingLevel: resting[resting.count / 2], model: adapter.model, inputVolume: adapter.inputVolume)
        }
        check = teach()
        readings = steps.compactMap { step in
            guard let side = step.side, let prints = record(step.id)?.prints, !prints.isEmpty,
                let check = teach(without: step.id)
            else { return nil }
            return Reading(step: step.id, truth: side, reading: check.reading(of: prints))
        }
        asleep = record("asleep").flatMap { record in check?.reading(of: record.prints) }
    }
}
