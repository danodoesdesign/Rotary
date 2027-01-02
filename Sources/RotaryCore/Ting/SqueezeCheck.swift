/// Recognises somebody squeezing the Ting, saying something and letting go.
///
/// The Ting's microphone is only on while its handle is squeezed. So the line
/// is flat, then there is sound, then it is flat again at the very same level.
/// An ordinary microphone never goes that flat, and plugging something in is
/// too short to count.
///
/// The levels were checked against a real Ting. It can't tell a squeeze from
/// the click of letting go, so it counts squeezes no better than roughly.
public enum SqueezeCheck {
    /// How far above the resting level counts as sound, in dB.
    static let loud: Float = 12
    /// How far from it still counts as resting.
    static let flat: Float = 3
    /// Sound that makes a squeeze, in steps of ten milliseconds.
    static let shortest = 25
    /// Pauses shorter than this belong to the same squeeze.
    static let pause = 40
    /// How long an effect may ring on before the line has to be flat again.
    static let tail = 500

    /// - Parameter learned: The resting level this adapter had with the Ting in
    ///   it, once it has been measured.
    /// - Returns: The steps each squeeze lasted for.
    public static func squeezes(in steps: [Float], restingAt learned: Float? = nil) -> [ClosedRange<Int>] {
        // Nearly always nothing at all stands out, and then there is nothing to
        // work out: the resting level is no lower than the quietest step.
        guard let quietest = steps.min(), let loudest = steps.max(), loudest > quietest + loud else { return [] }
        guard let resting = SoundLevels.restingLevel(of: steps) else { return [] }
        if let learned, abs(resting - learned) > flat { return [] }
        let sounds = sounds(in: steps, above: resting + loud)
        return sounds.filter { sound in
            // Flat for half a second before it, up to where the handle clicks…
            let before = steps[max(sound.lowerBound - 60, 0)..<max(sound.lowerBound - 10, 0)]
            // …and again afterwards, once the sound has had time to die away.
            // The Ting's echo and spring effects can take seconds over that.
            let last = min(sound.upperBound + tail, steps.count - 50)
            return before.count >= 20 && isFlat(before, at: resting)
                && stride(from: sound.upperBound + 10, through: last, by: 10).contains { end in
                    isFlat(steps[end..<(end + 50)], at: resting)
                }
        }
    }

    private static func sounds(in steps: [Float], above level: Float) -> [ClosedRange<Int>] {
        var sounds: [ClosedRange<Int>] = []
        var current: (first: Int, last: Int, loud: Int)?
        func finish() {
            if let current, current.loud >= shortest { sounds.append(current.first...current.last) }
        }
        for (index, step) in steps.enumerated() where step > level {
            if let sound = current, index - sound.last < pause {
                current = (sound.first, index, sound.loud + 1)
            } else {
                finish()
                current = (index, index, 1)
            }
        }
        finish()
        return sounds
    }

    private static func isFlat(_ steps: ArraySlice<Float>, at level: Float) -> Bool {
        steps.count { abs($0 - level) < flat } * 10 > steps.count * 9
    }
}
