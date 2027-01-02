/// Follows the POP Phone's button from the press, which Karabiner reports, to
/// when it is let go, which only the phone's microphone gives away.
///
/// The button clicks loudly on its way in and again on its way out. In between
/// the phone mutes its microphone, so nothing said can be taken for a click.
/// If the click is missed, the hiss of the microphone coming back will do.
///
/// Levels are in dBFS, in steps of ten milliseconds.
struct ButtonFollower: Sendable {
    private(set) var isHeld = false

    /// A click gets at least this loud…
    static let loud: Float = -22
    /// …and rises by this much in four steps. Real ones reach -12 to -8 from
    /// below -60.
    static let rise: Float = 25
    /// Karabiner's word of a press comes a little after the click: 70 ms, and
    /// the time it takes to get here.
    static let lookBack = 35
    /// If the click in hasn't been heard yet, it may still come this soon.
    static let clickInWithin = 8
    /// One click can rise twice.
    static let apart = 9
    /// The microphone is back when it has been this much above the muted line
    /// for this long. A real one hisses 12 dB above it.
    static let hiss: Float = 6
    static let hissFor = 50
    /// Nobody holds it for this long, so something has gone wrong.
    static let longestHold = 5 * 60 * SoundLevels.stepsPerSecond

    private var recent: [Float] = []
    private var now = 0
    /// When the last clicks were, since the last press ended.
    private var clicks: [Int] = []
    private var pressedAt = 0
    private var clickIn: Int?
    /// The quietest it has been since the press.
    private var quietest = Float.infinity
    private var hissing = 0

    /// Karabiner says that the button was pressed.
    mutating func press() {
        isHeld = true
        pressedAt = now
        (quietest, hissing) = (.infinity, 0)
        let heard = clicks.filter { $0 > now - Self.lookBack }
        clickIn = heard.first
        clicks = []
        // A quick press can be over by the time word of it gets here.
        if heard.count > 1 { letGo() }
    }

    mutating func hear(_ steps: some Sequence<Float>) {
        for step in steps { hear(step) }
    }

    mutating func letGo() {
        isHeld = false
        clickIn = nil
        clicks = []
    }

    private mutating func hear(_ level: Float) {
        now += 1
        let before = recent.min() ?? level
        recent.append(level)
        if recent.count > 4 { recent.removeFirst() }
        if level >= Self.loud, level - before >= Self.rise { clicked() }
        guard isHeld else { return }

        // The muted line only ever gets quieter, once the click has died away.
        quietest = min(quietest, level)
        hissing = level > quietest + Self.hiss ? hissing + 1 : 0
        if hissing >= Self.hissFor || now - pressedAt >= Self.longestHold { letGo() }
    }

    private mutating func clicked() {
        if let last = clicks.last ?? clickIn, now - last < Self.apart { return }
        guard isHeld else {
            clicks = clicks.suffix(3) + [now]
            return
        }
        if clickIn == nil, now - pressedAt <= Self.clickInWithin { clickIn = now } else { letGo() }
    }
}
