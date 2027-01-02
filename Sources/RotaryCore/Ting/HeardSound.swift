/// What the checks need from the sound an adapter picks up: how loud it was,
/// and prints of the seconds in which nothing happened. The sound itself is
/// not kept.
public struct HeardSound: Sendable {
    /// The level every ten milliseconds, for the last while.
    public private(set) var steps: [Float] = []
    /// How loud just the hiss was in each of them.
    public private(set) var hiss: [Float] = []
    /// One print for each whole second of silence, for the last while.
    public private(set) var quiet: [SoundPrint] = []
    /// Every quiet second ever heard, to tell when there is a new one.
    public private(set) var quietTotal = 0
    /// Everything ever heard, in steps: it stops growing if the sound stops.
    public private(set) var total = 0

    private var levels: SoundLevels
    /// Only the Ting is known by its silence.
    private var printer: SoundPrinter?

    /// Long enough for a squeeze and the silence either side of it.
    static let stepsKept = 20 * SoundLevels.stepsPerSecond
    /// Rotary listens for hours, so this can't grow for ever.
    static let quietKept = 60

    /// - Parameter takesPrints: Whether the seconds of silence matter too.
    public init(sampleRate: Double = 48000, takesPrints: Bool = true) {
        levels = SoundLevels(sampleRate: sampleRate)
        printer = takesPrints ? SoundPrinter(sampleRate: sampleRate) : nil
    }

    /// - Returns: How many steps that made.
    @discardableResult
    public mutating func add(_ samples: [Float]) -> Int {
        levels.add(samples)
        steps += levels.steps
        hiss += levels.hiss
        let new = levels.steps.count
        total += new
        levels.forget()
        // Each print covers a second of steps, the newest one the last whole
        // second there is.
        let prints = printer?.add(samples) ?? []
        let second = SoundLevels.stepsPerSecond
        for (index, print) in prints.enumerated() {
            let end = steps.count - total % second - (prints.count - 1 - index) * second
            if end >= second, Self.isQuiet(steps[(end - second)..<end]) {
                quiet.append(print)
                quietTotal += 1
            }
        }
        if quiet.count > Self.quietKept { quiet.removeFirst(quiet.count - Self.quietKept) }
        if steps.count > Self.stepsKept {
            steps.removeFirst(steps.count - Self.stepsKept)
            hiss.removeFirst(hiss.count - Self.stepsKept)
        }
        return new
    }

    /// Adds levels alone, for tests that have no sound.
    mutating func add(levels: [Float], hiss: [Float]) {
        steps += levels
        self.hiss += hiss
        total += levels.count
    }

    /// Drops all of it but the counts, which the seconds are measured by.
    public mutating func forget() {
        steps = []
        hiss = []
        quiet = []
    }

    private static func isQuiet(_ steps: ArraySlice<Float>) -> Bool {
        let middle = steps.sorted()[steps.count / 2]
        let strays = steps.count { abs($0 - middle) >= SqueezeCheck.flat }
        return strays * 10 < steps.count && !steps.contains { $0 > middle + SqueezeCheck.loud }
    }
}
