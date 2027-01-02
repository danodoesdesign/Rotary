/// Follows the Ting's handle by its sound alone: when it is squeezed, and when
/// it is let go.
///
/// The Ting switches its microphone on with the handle, which is easy to hear.
/// It also mutes itself about a third of a second after the last sound, so a
/// held handle in a pause is as silent as one let go. The difference is in how
/// the microphone's hiss goes: muted it fades, over 80 milliseconds or more,
/// and let go it is cut off within 20. If the Ting was muted already, the
/// click of the handle opens the microphone just before that.
///
/// A hold lasts until that is heard. It can be missed: some effects echo for so
/// long that they cover it, and a click can be too soft. Then the next squeeze,
/// which starts with two clicks and an open microphone, ends the hold and starts
/// another. Failing that, so does `longSilence`.
public struct HandleFollower: Sendable {
    public private(set) var isHeld = false
    /// Whether it listens for the handle being let go, or takes any pause for
    /// that.
    public var listensForClick = true

    /// Everything here is in dB above the line at rest, and in steps of ten
    /// milliseconds.
    static let loud: Float = 30
    static let flat: Float = 5
    /// The open microphone hisses at about 50.
    static let open: Float = 45
    /// A click starts from at least this loud…
    static let clickPeak: Float = 64
    /// …falls by this much in two steps…
    static let clickFall: Float = 22
    /// …is below this within ten, and stays there for twelve.
    static let clickFloor: Float = 39
    static let clickWithin = 10
    static let clickStays = 12
    /// The hiss of an open microphone, above its own line at rest. It was 32 in
    /// the guided test…
    static let hissOpen: Float = 22
    /// …and this is none. Far below the line, the sound itself has dropped out.
    static let hissGone: ClosedRange<Float> = -12...10
    /// It stays away for this long.
    static let cutStays = 4
    /// Silence that ends a hold if letting go wasn't heard.
    public static let longSilence = 10 * SoundLevels.stepsPerSecond
    /// Silence that counts as letting go if nobody listens for that, once
    /// something has been said. With the third of a second before the Ting mutes itself, a pause in speech can
    /// last nearly two seconds. In the guided test the longest was 1.35.
    public static let pause = SoundLevels.stepsPerSecond * 3 / 2
    /// The same before the first word. In the guided test a real Ting was held
    /// in silence for two and a half seconds.
    public static let pauseBeforeSpeaking = 3 * SoundLevels.stepsPerSecond
    /// Sound that makes something said. A real hello came to 80 steps with the
    /// handle's own sound, and two bumps to a held handle to 64.
    static let said = 70
    /// Sound that carries on after a pause. A click is shorter.
    static let carriesOn = 20
    /// Nobody talks for this long, so something has gone wrong.
    public static let longestHold = 5 * 60 * SoundLevels.stepsPerSecond

    private enum State {
        case free
        case held
        /// Silent for so long that it was taken to be let go, but no click was
        /// heard. The handle may still be down.
        case doubtful
        /// Held for too long to be true. It has to go quiet before it counts
        /// again.
        case stuck
    }

    /// How many steps back it looks.
    private static let remembered = 48

    private var state = State.free
    /// The last while, oldest first.
    private var recent: [Float] = []
    /// The same for the hiss, or nothing if that isn't known.
    private var recentHiss: [Float] = []
    /// A second squeeze was heard, so this one is over and the next begins.
    private var isSqueezedAgain = false
    /// Steps since the last sound, and since the state changed.
    private var quietFor = 0
    /// Only try to recover a missed release just after a sustained silence.
    /// A short gap between words can also precede two loud sounds.
    private var recoveryWindow = 0
    private var stateFor = 0
    /// How long the microphone has been open without a break. It hisses.
    private var openFor = 0
    /// Steps with sound in them since the handle was squeezed.
    private var heardFor = 0

    public init() {}

    /// - Parameters:
    ///   - steps: New levels, in dBFS.
    ///   - resting: The level of the line when nothing happens on it.
    ///   - hiss: The same two for the hiss alone. Without it, only a sharp
    ///     click can be heard to let go.
    ///   - isKnown: Whether the Ting is known to be there. If not, it takes
    ///     the steady hiss of its open microphone to believe in a squeeze.
    public mutating func hear(
        _ steps: some Collection<Float>, restingAt resting: Float,
        hiss: (steps: some Collection<Float>, resting: Float), isKnown: Bool
    ) {
        for (step, high) in zip(steps, hiss.steps) { hear(step - resting, high - hiss.resting, isKnown: isKnown) }
    }

    public mutating func hear(_ steps: some Collection<Float>, restingAt resting: Float, isKnown: Bool) {
        for step in steps { hear(step - resting, nil, isKnown: isKnown) }
    }

    /// No samples arrived. Opening another app's microphone can interrupt
    /// the adapter for just over a second. Keep the hold through that gap,
    /// but never compare levels on opposite sides of it to detect a cut.
    mutating func missedSound(for gap: Duration) {
        guard gap >= .milliseconds(200) else { return }
        if gap >= .milliseconds(1250), isHeld {
            reset()
            return
        }
        recent.removeAll(keepingCapacity: true)
        recentHiss.removeAll(keepingCapacity: true)
        openFor = 0
        recoveryWindow = 0
        quietFor = 0
    }

    /// Lets go, whatever was heard.
    public mutating func reset() {
        let listensForClick = listensForClick
        self = HandleFollower()
        self.listensForClick = listensForClick
    }

    private mutating func hear(_ level: Float, _ hiss: Float?, isKnown: Bool) {
        recent.append(level)
        if recent.count > Self.remembered { recent.removeFirst() }
        if let hiss { recentHiss.append(hiss) } else { recentHiss = [] }
        if recentHiss.count > Self.remembered { recentHiss.removeFirst() }
        quietFor = level >= Self.loud ? 0 : quietFor + 1
        if quietFor >= SoundLevels.stepsPerSecond / 2 {
            recoveryWindow = Self.remembered
        } else if recoveryWindow > 0 {
            recoveryWindow -= 1
        }
        // An effect can ring on long after the microphone has closed.
        let isOpen = hiss.map { $0 >= Self.hissOpen } ?? (level >= Self.open)
        openFor = isOpen ? openFor + 1 : 0
        stateFor += 1
        if level >= Self.loud { heardFor += 1 }

        switch state {
        case .free:
            let isSqueeze = isKnown ? isSqueezedAgain || hasRisen || hasOpened || openFor >= 30 : hasFirstSqueeze
            if isSqueeze {
                isSqueezedAgain = false
                heardFor = 0
                move(to: .held)
            }
        case .held:
            if hasLetGo {
                move(to: .free)
            } else if listensForClick, stateFor > Self.remembered, hasSqueezedAgain {
                isSqueezedAgain = true
                move(to: .free)
            } else if quietFor >= patience {
                move(to: .doubtful)
            } else if stateFor >= Self.longestHold {
                move(to: .stuck)
            }
        case .doubtful:
            // After the safety timeout, speech alone mustn't start another
            // dictation. In pause mode the user has opted into that behavior.
            if hasLetGo {
                move(to: .free)
            } else if listensForClick ? hasSqueezedAgain : openFor >= Self.carriesOn {
                move(to: .held)
            }
        case .stuck:
            if quietFor >= Self.pauseBeforeSpeaking { move(to: .free) }
        }
    }

    /// How much silence ends a hold.
    private var patience: Int {
        if listensForClick { return Self.longSilence }
        return heardFor >= Self.said ? Self.pause : Self.pauseBeforeSpeaking
    }

    private mutating func move(to state: State) {
        self.state = state
        stateFor = 0
        if case .held = state { isHeld = true } else { isHeld = false }
    }

    private var hasFirstSqueeze: Bool {
        guard openFor >= 8 else { return false }
        if recent.suffix(8).allSatisfy({ $0 <= 60 }) { return true }

        // With music playing even a quiet squeeze can be louder than that.
        // Require a flat line before the opening and steady mic hiss after
        // it. A cable crackling on its way in does not provide both.
        let start = recentHiss.count - openFor
        guard openFor >= 10, start >= 7, recentHiss.count == recent.count else { return false }
        let rest = (start - 7)..<(start - 1)
        guard recent[rest].allSatisfy({ abs($0) < Self.flat }),
            recentHiss[rest].allSatisfy(Self.hissGone.contains) else { return false }
        let steady = recentHiss.suffix(8)
        guard let low = steady.min(), let high = steady.max() else { return false }
        return low >= 28 && high <= 48 && high - low <= 5
    }

    /// Two loud steps, straight up from a flat line. A cable on its way out
    /// crackles first, and the echoes of an effect never leave the line flat.
    private var hasRisen: Bool {
        guard recent.count >= 12, recent.suffix(2).allSatisfy({ $0 >= Self.loud }) else { return false }
        // The microphone hisses as it opens. Without that it isn't the handle.
        guard recentHiss.suffix(2).allSatisfy({ $0 >= Self.hissOpen - 4 }) else { return false }
        // The rise itself may have taken a step.
        return recent.dropLast(3).suffix(8).allSatisfy { $0 < Self.flat }
    }

    /// The same once the hiss alone was gone, which it is as soon as the handle
    /// is let go, whatever else still rings on.
    private var hasOpened: Bool {
        guard recentHiss.count >= 8, recent.suffix(2).allSatisfy({ $0 >= Self.loud }) else { return false }
        return recentHiss.suffix(2).allSatisfy { $0 >= Self.hissOpen }
            && recentHiss.dropLast(3).suffix(5).allSatisfy(Self.hissGone.contains)
    }

    private var hasLetGo: Bool { listensForClick && (hasBeenCut || hasClicked) }

    /// The hiss of the open microphone, gone within two steps.
    private var hasBeenCut: Bool {
        let stays = Self.cutStays
        guard recentHiss.count >= stays + 2 else { return false }
        let before = recentHiss.count - stays - 2
        guard recentHiss.suffix(stays).allSatisfy(Self.hissGone.contains) else { return false }
        if recentHiss[before] >= Self.hissOpen { return true }

        // A gentle release can cut the sound halfway through the Ting's
        // automatic fade. The hiss is already low, but the whole signal
        // falls to the resting line in 20 ms. A normal fade takes longer.
        guard before >= 4, recentHiss[before] > Self.hissGone.upperBound,
            recentHiss[(before - 4)..<before].contains(where: { $0 >= Self.hissOpen })
        else { return false }
        let prior = recent[recent.count - stays - 2]
        let tail = recent.suffix(stays)
        return prior >= Self.loud && tail.allSatisfy { Self.hissGone.contains($0) && prior - $0 >= Self.clickFall }
    }

    /// The whole of a squeeze, from silence: the microphone opens with a pop, the
    /// handle clicks a moment later, and then there is nothing but steady hiss.
    /// Somebody talking on, or knocking the Ting, makes no such thing.
    private var hasSqueezedAgain: Bool {
        guard recoveryWindow > 0, recentHiss.count == Self.remembered, recent.count == Self.remembered else { return false }
        let steady = recentHiss.suffix(8)
        guard let low = steady.min(), let high = steady.max(), low >= Self.hissOpen, high - low <= 4,
            recent.suffix(8).allSatisfy({ $0 <= 66 }),
            // The first step after the silence.
            let last = recentHiss.lastIndex(where: Self.hissGone.contains), last >= 7,
            recentHiss[(last - 7)...last].allSatisfy(Self.hissGone.contains),
            recent.dropFirst(last + 1).prefix(4).contains(where: { $0 >= Self.clickPeak })
        else { return false }
        return ((last + 4)...(last + 15)).contains { click in
            click < recentHiss.count - 8 && recentHiss[click] >= 50 && recentHiss[click] - recentHiss[click - 2] >= 12
        }
    }

    /// The click of letting go, twelve quiet steps after it.
    private var hasClicked: Bool {
        let stays = Self.clickStays
        guard listensForClick, recent.count > stays + Self.clickWithin + 1, recent.suffix(stays).allSatisfy({ $0 < Self.clickFloor })
        else { return false }
        let floor = recent.count - stays
        // The last loud step before the quiet, not long before it.
        guard recent[floor - 1] >= Self.clickFloor,
            let peak = (max(floor - Self.clickWithin, 0)..<floor).last(where: { recent[$0] > Self.clickPeak })
        else { return false }
        return recent[peak] - recent[peak + 2] >= Self.clickFall
    }
}
