import Foundation
import Testing

@testable import RotaryCore

@Suite("Telling an empty adapter from one with the Ting in, on made-up silence")
struct RestingCheckTests {
    /// Recordings of one side: levels that wander a little every second, and
    /// a little more every time something is plugged in.
    private func takes(_ count: Int, louder: Double, seconds: Int = 8, seed: Int) -> [[SoundPrint]] {
        var random = SystemLike(state: UInt64(seed))
        return (0..<count).map { _ in
            let plug = (0..<13).map { _ in Double.random(in: -1...1, using: &random) }
            return (0..<seconds).map { _ in
                SoundPrint(
                    levels: (0..<13).map { band in
                        -95 + (band < 4 ? louder : 0) + plug[band] + Double.random(in: -0.6...0.6, using: &random)
                    })
            }
        }
    }

    private struct SystemLike: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (state ^ (state >> 33)) &* 0xFF51_AFD7_ED55_8CCD
        }
    }

    private func check(louder: Double, takes count: Int = 5) -> RestingCheck? {
        RestingCheck(
            empty: takes(count, louder: 0, seed: 11), pluggedIn: takes(count, louder: louder, seed: 12),
            restingLevel: -84, model: "USB Audio Device:0D8C:0014", inputVolume: 0.5)
    }

    @Test("A clear difference is learned and recognised")
    func clear() throws {
        let check = try #require(check(louder: 8))
        #expect(check.isReliable)
        var wrong = 0
        for (empty, pluggedIn) in zip(takes(20, louder: 0, seed: 21), takes(20, louder: 8, seed: 22)) {
            if check.reading(of: Array(empty.prefix(2))) == .pluggedIn { wrong += 1 }
            if check.reading(of: Array(pluggedIn.prefix(2))) == .empty { wrong += 1 }
        }
        #expect(wrong == 0)
        #expect(check.reading(of: takes(1, louder: 0, seed: 31)[0]) == .empty)
        #expect(check.reading(of: takes(1, louder: 8, seed: 32)[0]) == .pluggedIn)
    }

    @Test("Without a clear difference it never guesses", arguments: [0.0, 0.5, 1])
    func same(louder: Double) throws {
        let check = try #require(check(louder: louder))
        #expect(!check.isReliable)
        for take in takes(10, louder: louder, seed: 41) + takes(10, louder: 0, seed: 42) {
            #expect(check.reading(of: take) == .unsure)
        }
    }

    @Test("Something unlike either is not forced into one")
    func strange() throws {
        let check = try #require(check(louder: 8))
        let loud = SoundPrint(levels: [Double](repeating: -50, count: 13))
        #expect(check.reading(of: [loud, loud]) == .unsure)
    }

    @Test("It wants three recordings of each and two seconds to read")
    func enough() throws {
        #expect(check(louder: 8, takes: 2) == nil)
        let check = try #require(check(louder: 8, takes: 3))
        #expect(check.reading(of: [takes(1, louder: 0, seed: 51)[0][0]]) == .unsure)
    }

    @Test("It only fits the adapter it learned, at the same input volume")
    func fits() throws {
        let check = try #require(check(louder: 8))
        let adapter = AudioDevice(
            uid: "a", name: "USB Audio Device", model: "USB Audio Device:0D8C:0014", inputVolume: 0.5)
        #expect(check.fits(adapter))
        var changed = adapter
        changed.inputVolume = 0.8
        #expect(!check.fits(changed))
        changed = adapter
        changed.model = "Other:1234:0001"
        #expect(!check.fits(changed))
    }

    @Test("It can be saved and read back")
    func saved() throws {
        let check = try #require(check(louder: 8))
        #expect(try JSONDecoder().decode(RestingCheck.self, from: JSONEncoder().encode(check)) == check)
    }
}
