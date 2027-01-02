import RotaryCore

/// What one step of the guided test picked up. No sound in it: only levels.
struct TingTestRecord: Codable, Equatable, Sendable {
    var step: String
    var title: String
    /// Seconds since the test began.
    var startedAt: Double
    /// Levels every ten milliseconds since the step was shown, in dBFS.
    var levels: [Float] = []
    /// The same for a second channel, if the adapter has one.
    var otherLevels: [Float] = []
    /// Where in `levels` the listening began.
    var listenedFrom = 0
    var prints: [SoundPrint] = []
    /// The level the line rested at while listening.
    var restingLevel: Float?
    /// Squeezes heard while listening, and before that.
    var squeezes = 0
    var earlierSqueezes = 0
    /// The file with its sound, if that was kept.
    var clip: String?

    var loudest: Float? { levels.dropFirst(listenedFrom).max() }

    /// How far the loudest sound stood out from the silence, in dB.
    var rise: Float {
        guard let loudest, let restingLevel else { return 0 }
        return loudest - restingLevel
    }
}
