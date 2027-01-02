/// Decides whether the Ting is there, from the little a Mac can find out.
///
/// Three things count, in order. The adapter has to be there. On an adapter
/// that has been measured, the sound of its silence says whether the Ting is
/// in it. And on any adapter, a squeeze shows that it is. It never goes live
/// on a guess.
public struct TingDetector: Sendable {
    /// The Ting starts to save power five minutes after its handle is let go,
    /// says teenage engineering. In the guided test it had grown quieter by the
    /// time it was looked at, six minutes after.
    public static let quietBeforeSleep = 5 * 60 * SoundLevels.stepsPerSecond

    public private(set) var adapter: AudioDevice?
    private var isThere = false
    private var isAsleep = false
    private var isMicrophoneAllowed = true
    /// The adapter offers an input, but it would not open.
    private var isDeaf = false
    /// The latest reading, and how many times in a row it has come up.
    private var readings: (last: RestingCheck.Reading, count: Int) = (.unsure, 0)
    /// Steps of silence since the last sound.
    private var quietFor = 0

    public init() {}

    public var state: TingState {
        guard let adapter else { return .noAdapter }
        if !isMicrophoneAllowed { return .noMicrophone }
        if adapter.inputChannels == 0 || isDeaf { return .adapterCannotHear }
        if isThere { return .connected }
        if readings.last == .empty, readings.count > 0 { return .adapterEmpty }
        return isAsleep ? .asleep : .unsure
    }

    /// The adapter arrived, left, or was swapped for another. Whatever was
    /// known about the last one is forgotten.
    public mutating func setAdapter(_ adapter: AudioDevice?) {
        let isSame = adapter?.object == self.adapter?.object && adapter?.uid == self.adapter?.uid
        self.adapter = adapter
        guard !isSame else { return }
        isDeaf = false
        forget()
    }

    /// Nothing is being listened to any more, so nothing is known either.
    public mutating func forget() {
        isThere = false
        isAsleep = false
        readings = (.unsure, 0)
        quietFor = 0
    }

    public mutating func setMicrophoneAllowed(_ isAllowed: Bool) {
        isMicrophoneAllowed = isAllowed
    }

    /// Whether the adapter could be opened to listen to it.
    public mutating func setAdapterOpened(_ hasOpened: Bool) {
        isDeaf = !hasOpened
    }

    public mutating func heardSqueeze() {
        guard adapter != nil else { return }
        isThere = true
        isAsleep = false
        readings = (.unsure, 0)
        quietFor = 0
    }

    /// One reading of the adapter's silence. It takes two alike in a row to
    /// change anything.
    public mutating func heardSilence(_ reading: RestingCheck.Reading) {
        guard adapter != nil else { return }
        readings = reading == readings.last ? (reading, readings.count + 1) : (reading, 1)
        guard readings.count >= 2 else { return }
        switch reading {
        case .empty:
            isThere = false
            isAsleep = false
        case .pluggedIn where !isAsleep:
            // Once it is taken to be asleep, only a squeeze or a new plug-in
            // brings it back: a Ting on USB power can stay awake for longer.
            if !isThere { quietFor = 0 }
            isThere = true
        case .pluggedIn, .unsure:
            break
        }
    }

    /// Time went by, in steps of sound that arrived.
    /// - Parameter wasQuiet: Whether nothing was heard in all of it.
    public mutating func passed(_ steps: Int, wasQuiet: Bool) {
        quietFor = wasQuiet ? quietFor + steps : 0
        guard isThere, quietFor >= Self.quietBeforeSleep else { return }
        isThere = false
        isAsleep = true
    }
}
