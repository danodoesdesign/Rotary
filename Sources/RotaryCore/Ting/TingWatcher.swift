import Foundation

/// Finds the Ting: watches for its adapter and, if asked to, listens to that
/// adapter, and nothing else, for as long as it is there.
@MainActor
public final class TingWatcher: TingWatching {
    public var state: TingState {
        let state = detector.state
        if hasNoSignal && (state == .unsure || state == .asleep) { return .noSignal }
        return state
    }

    public private(set) var isPluggedIn = false

    public var isListening = true {
        didSet { if isListening != oldValue { refresh() } }
    }

    public var listensForClick: Bool {
        get { handle.listensForClick }
        set { handle.listensForClick = newValue }
    }

    public var isSqueezed: Bool { handle.isHeld }

    public var adapterName: String? { detector.adapter?.name }

    public var level: Float {
        guard state.isConnected else { return 0 }
        // The loudest of the last fifty milliseconds.
        return ear.heard.steps.suffix(5).max().map(AudioLevelScale.normalised(decibels:)) ?? 0
    }

    private var detector = TingDetector()
    private var hasNoSignal = false
    private let system: SoundSystem
    private var observation: SoundSystem.Observation?
    private let devices: () -> [AudioDevice]
    private let ear: any SoundListening
    /// Tells the adapter empty from plugged in, on the one it was measured on.
    private let check: RestingCheck?
    private let pause: Duration
    private var handle = HandleFollower()
    private var onChange: (@MainActor () -> Void)?
    private var isWatching = false
    private var listening: Task<Void, Never>?
    /// The listening before that, which may still be opening the adapter.
    private var former: Task<Void, Never>?

    /// Without a sound for this long the adapter is taken to be gone: macOS
    /// can stop delivering sound without saying why.
    static let patience: Duration = .seconds(3)
    /// How far the hiss of the measured adapter at rest is below all of it.
    static let hissBelow: Float = 6
    /// How much has to be heard before the quietest of it is silence.
    static let enoughForSilence = 5 * SoundLevels.stepsPerSecond
    /// The slower checks are made this often, in steps of sound.
    static let checkEvery = 10
    /// What silence sounds like is worked out again this often. It is the
    /// quietest of many seconds, so it barely moves.
    static let restEvery = 50

    /// - Parameters:
    ///   - devices: The Mac's sound devices at this moment.
    ///   - pause: The longest time between looks at what has been heard. The ear
    ///     says when to look sooner.
    public init(
        devices: @escaping () -> [AudioDevice] = AudioDeviceList.devices, ear: any SoundListening = AdapterEar(),
        check: RestingCheck? = .measured, pause: Duration = .milliseconds(100), system: SoundSystem = .shared
    ) {
        self.system = system
        self.devices = devices
        self.ear = ear
        self.check = check
        self.pause = pause
    }

    // MARK: TingWatching

    public func start(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        isWatching = true
        observation = system.observe { [weak self] in self?.look() }
        look()
    }

    public func stop() {
        isWatching = false
        observation = nil
        stopListening()
        detector.setAdapter(nil)
        isPluggedIn = false
        onChange = nil
    }

    public func refresh() {
        guard isWatching else { return }
        // A stalled USB input can keep sending silent buffers on the same
        // device ID. Reopen that stream only when asked to retry.
        if state == .noSignal { stopListening() }
        look()
        // What is known may be old, so ask again. That looks once more.
        system.reload()
    }

    private func look() {
        guard isWatching else { return }
        let found = TingAdapter.find(in: devices())
        isPluggedIn = found != nil
        let adapter = isListening ? found : nil
        if adapter?.object != detector.adapter?.object || adapter?.uid != detector.adapter?.uid { stopListening() }
        detector.setAdapter(adapter)
        startListening()
        onChange?()
    }

    // MARK: Listening

    /// The check, if it was taught with this adapter as it is now.
    private var usableCheck: RestingCheck? {
        guard let check, let adapter = detector.adapter, check.fits(adapter) else { return nil }
        return check
    }

    private func startListening() {
        guard listening == nil, let adapter = detector.adapter, adapter.inputChannels > 0 else { return }
        listening = Task { [weak self, ear, former] in
            await former?.value
            guard !Task.isCancelled else { return }
            let isAllowed = await ear.requestAccess()
            guard !Task.isCancelled, let self else { return }
            detector.setMicrophoneAllowed(isAllowed)
            onChange?()
            guard isAllowed else { return finished() }
            let hasOpened = await ear.start(adapter)
            guard !Task.isCancelled else {
                // It was stopped before the adapter had opened, so stopping
                // it then did nothing.
                ear.stop()
                return
            }
            detector.setAdapterOpened(hasOpened)
            onChange?()
            guard hasOpened else { return finished() }
            await listen()
        }
    }

    /// Listening came to nothing. Refresh, or a new adapter, tries again.
    private func finished() {
        listening = nil
    }

    private func stopListening() {
        if let listening {
            listening.cancel()
            former = listening
        }
        listening = nil
        ear.stop()
        hasNoSignal = false
        handle.reset()
    }

    /// Reads what the ear has heard, and calls `onChange` when that changes
    /// something.
    private func listen() async {
        let clock = ContinuousClock()
        // From nothing: some may have been heard before this began.
        var last = (total: 0, at: clock.now)
        var checked = 0
        var rested = 0
        var quietRead = 0
        var resting = usableCheck?.restingLevel
        var hissResting = resting.map { $0 - Self.hissBelow }
        while !Task.isCancelled {
            await ear.wait(atMost: pause)
            guard !Task.isCancelled else { return }
            let heard = ear.heard
            let before = (state: state, isSqueezed: isSqueezed)
            if heard.total != last.total {
                // It starts from nothing again if the adapter's rate changes.
                if heard.total < last.total { (last.total, checked, rested, quietRead) = (0, 0, 0, 0) }
                let new = heard.total - last.total
                last = (heard.total, clock.now)
                let steps = heard.steps.suffix(new)
                // While it is held there may be no silence to measure, nor just
                // after what was heard was forgotten: what it was before holds.
                if usableCheck == nil, !handle.isHeld,
                    resting == nil || (heard.steps.count >= Self.enoughForSilence && heard.total - rested >= Self.restEvery)
                {
                    rested = heard.total
                    resting = SoundLevels.restingLevel(of: heard.steps)
                    hissResting = SoundLevels.restingLevel(of: heard.hiss)
                }
                if let resting, let hissResting {
                    detector.passed(new, wasQuiet: !steps.contains { $0 > resting + SqueezeCheck.loud })
                    // The hiss of an unknown adapter's microphone proves nothing.
                    if state.isConnected || usableCheck != nil {
                        for (step, hiss) in zip(steps, heard.hiss.suffix(new)) {
                            let wasHeld = handle.isHeld
                            handle.hear([step], restingAt: resting, hiss: ([hiss], hissResting), isKnown: state.isConnected)
                            // One can follow another at once: a second squeeze
                            // lets go of the first. None may be missed.
                            if handle.isHeld != wasHeld {
                                // The first squeeze can establish the connection.
                                // Report it even if its release is in this same read.
                                if handle.isHeld { detector.heardSqueeze() }
                                onChange?()
                            }
                            guard !Task.isCancelled else { return }
                        }
                    }
                    if handle.isHeld { detector.heardSqueeze() }
                }
            } else if clock.now - last.at > Self.patience {
                stopListening()
                detector.setAdapter(nil)
                onChange?()
                return
            } else {
                handle.missedSound(for: clock.now - last.at)
            }

            if heard.total - checked >= Self.checkEvery {
                checked = heard.total
                check(heard, &quietRead)
            }
            // An unconfirmed Ting needs 80 ms of steady hiss. A USB read
            // often provides only 10 ms. Keep that evidence across reads.
            if before.state.isConnected && !state.isConnected { handle.reset() }
            guard before != (state, isSqueezed) else { continue }
            if before.state.isConnected != state.isConnected {
                // What was heard has been acted on; it must not count twice.
                ear.forget()
                quietRead = heard.quietTotal
            }
            onChange?()
        }
    }

    /// The checks for whether the Ting is there at all.
    private func check(_ heard: HeardSound, _ quietRead: inout Int) {
        // The measured adapter rests near -84 dBFS. A silent USB stream
        // stayed near -112. Keep listening for a squeeze in either case.
        let window = 2 * SoundLevels.stepsPerSecond
        if let check = usableCheck, !state.isConnected, heard.steps.count >= window {
            hasNoSignal = heard.steps.suffix(window).allSatisfy { $0 < check.restingLevel - 18 }
        } else {
            hasNoSignal = false
        }

        if !state.isConnected,
            !SqueezeCheck.squeezes(in: heard.steps, restingAt: usableCheck?.restingLevel).isEmpty
        {
            detector.heardSqueeze()
        } else if let check = usableCheck, heard.quietTotal >= quietRead + 2, heard.quiet.count >= 2 {
            detector.heardSilence(check.reading(of: Array(heard.quiet.suffix(2))))
            quietRead = heard.quietTotal
        }
    }
}
