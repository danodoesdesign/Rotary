import Foundation

@testable import RotaryCore

/// Sound for the checks to listen to, made up from what is known about the
/// Ting: with its handle released it was a flat line at about -84 dBFS. None
/// of it was recorded.
struct MadeUpSound {
    static let sampleRate = 48000.0
    private(set) var samples: [Float] = []
    private var random: Repeatable

    init(seed: UInt64 = 1) {
        random = Repeatable(state: seed)
    }

    private struct Repeatable: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    private mutating func hiss() -> Double {
        let (one, two) = (Double.random(in: 1e-12..<1, using: &random), Double.random(in: 0..<1, using: &random))
        return (-2 * log(one)).squareRoot() * cos(2 * .pi * two)
    }

    private static func amplitude(_ decibels: Double) -> Double { pow(10, decibels / 20) }

    /// Steady hiss: an adapter, or an ordinary microphone in a room.
    mutating func rest(_ seconds: Double, at level: Double = -84) {
        let size = Self.amplitude(level)
        for _ in 0..<Int(seconds * Self.sampleRate) { samples.append(Float(hiss() * size)) }
    }

    /// A voice saying one short word after another, over the hiss of an open
    /// microphone.
    mutating func talk(
        words: Int = 1, pause: Double = 0.2, at level: Double = -26, room: Double = -58, wordLength: Double = 0.4
    ) {
        let (voice, hush) = (Self.amplitude(level), Self.amplitude(room))
        for word in 0..<words {
            for index in 0..<Int(wordLength * Self.sampleRate) {
                let time = Double(index) / Self.sampleRate
                let shape = sin(.pi * time / wordLength).squareRoot()
                let tone = (1...5).reduce(0.0) { $0 + sin(2 * .pi * 130 * Double($1) * time) / Double($1) }
                samples.append(Float(tone * shape * voice + hiss() * hush))
            }
            if word < words - 1 { rest(pause, at: room) }
        }
    }

    /// The crack of a plug going into its socket.
    mutating func click(at level: Double = -6) {
        let size = Self.amplitude(level)
        for index in 0..<Int(0.06 * Self.sampleRate) {
            samples.append(Float(hiss() * size * exp(-Double(index) / 400)))
        }
    }

    var steps: [Float] {
        var levels = SoundLevels(sampleRate: Self.sampleRate)
        levels.add(samples)
        return levels.steps
    }

    var heard: HeardSound {
        var heard = HeardSound(sampleRate: Self.sampleRate)
        heard.add(samples)
        return heard
    }
}
