import Foundation
import OSLog

/// Makes the device the Mac's microphone **only while an app is recording from
/// it**, and puts the previous microphone back the moment that ends.
///
/// Which microphone is the default says nothing about whether anybody is still
/// recording, so the truth comes from Core Audio's list of the processes that
/// are. An app that was recording before the hand-over doesn't count, nor do
/// Siri's listener and the level meter in Sound settings, which follow the
/// default input and would keep the device in charge for ever.
///
/// For the POP Phone, Karabiner switches the microphone when the button is
/// pressed, and this only restores it. For the Ting, it does both (see `take`
/// and `letGo`). A process that was already listening before a squeeze must
/// not keep the Ting selected after the dictation ends.
@MainActor
public final class MicSwap {
    public enum Status: Equatable, Sendable {
        /// The controller isn't managing the mic.
        case off
        /// Resting: the usual mic is in charge.
        case ready
        /// The device is the mic, or is about to be.
        case active
    }

    public private(set) var status: Status = .off

    /// Called when an app has stopped recording from the device.
    public var onRecordingEnded: (@MainActor () -> Void)?

    /// Whether the user wants the device to stay the mic, recording or not.
    public var isKept: @MainActor () -> Bool = { false }

    private let audio: any SystemAudioControlling
    /// The device's name as a sound input.
    private let deviceName: () -> String?
    /// Whether something else hands the mic to the device, as Karabiner does.
    private let armsItself: Bool
    private let fallbackInputName: String
    /// The start of the identifiers of processes that never count.
    private let ignored: [String]
    /// Those that were recording before the hand-over, once that is known.
    private var recordingBefore: Set<String>?
    private var handOvers = 0
    /// The device that `take` made the mic. Its name can be gone before the mic
    /// is back, as when Rotary quits and stops listening to it first.
    private var taken: String?
    /// Whether the handle is still down, whoever records.
    private var isTaken = false
    private let armGrace: TimeInterval
    /// How long the recorder must be quiet before the mic goes back from the Ting.
    private let stillness: Duration
    private var stillSince: ContinuousClock.Instant?
    private let logger = Logger(subsystem: "org.example.review.Rotary", category: "micswap")

    /// These listen to the default input all day, or whenever their page is
    /// open. Rotary itself listens for the waveform.
    public static let listeners =
        ["com.apple.CoreSpeech", "com.apple.systempreferences"] + [Bundle.main.bundleIdentifier].compactMap(\.self)
    /// Flow's helpers can seem to record before it has started.
    private static let wisprFlow = "com.electron.wispr-flow"

    /// The last other input we saw as default — the restore target.
    private var usualInput: String?

    /// The hand-off lifecycle. `armed` is the brief window after the default
    /// switches to the device but before an app has opened it; we must not restore
    /// during it, or we'd yank the mic back before the session starts. `leaving`
    /// is only for the Ting. It was let go and the recorder is settling.
    private enum Phase { case idle, armed, active, leaving }
    private var phase: Phase = .idle
    private var enabled = false
    private var armWorkItem: DispatchWorkItem?

    public init(
        audio: any SystemAudioControlling,
        deviceName: @escaping () -> String? = { PopPhoneIdentifier.audioDeviceName },
        armsItself: Bool = true,
        fallbackInputName: String = "MacBook Pro Microphone",
        ignored: [String] = MicSwap.listeners,
        // Grace between the mic going to the device and the app actually
        // opening it. Comfortably above the observed sub-second latency
        // so a slow cold-start never restores the mic mid-hand-off.
        armGrace: TimeInterval = 6.0,
        // Bridge brief gaps while a recorder closes or a second squeeze starts.
        stillness: Duration = .milliseconds(200)
    ) {
        self.audio = audio
        self.deviceName = deviceName
        self.armsItself = armsItself
        self.fallbackInputName = fallbackInputName
        self.ignored = ignored
        self.armGrace = armGrace
        self.stillness = stillness
    }

    public var isEnabled: Bool { enabled }

    /// Turns management on or off. Enabling starts observing Core Audio and
    /// immediately reconciles; disabling stops observing and leaves the mic on a
    /// sane device so nothing is left stranded on this one.
    public func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        if on {
            usualInput = currentUsualInput() ?? audio.builtInInputName()
            logger.notice("enabled; restore target = \(self.usualInput ?? "none", privacy: .public)")
            audio.startObserving(watchedDeviceNamed: deviceName() ?? "") { [weak self] in
                Task { @MainActor in self?.check() }
            }
            check()
        } else {
            cancelArm()
            pollWorkItem?.cancel()
            pollWorkItem = nil
            audio.stopObserving()
            if isDeviceDefault, armsItself || phase != .idle { restoreDefault() }
            phase = .idle
            isTaken = false
            setStatus(.off)
            logger.notice("disabled")
        }
    }

    /// Makes the device the mic, until `letGo` and the end of any recording.
    public func take() {
        guard enabled, !isKept(), let name = deviceName() else { return }
        if isDeviceDefault {
            // The last recording is only just ending, or it is always the mic.
            guard phase != .idle else { return }
            isTaken = true
            if isRecording {
                phase = .active
                setStatus(.active)
            } else {
                noteWhoRecords()
                arm()
            }
            return
        }
        usualInput = audio.defaultInputName()
        // Before the switch, which nobody can have answered yet.
        noteWhoRecords()
        guard audio.setDefaultInput(named: name) else { return }
        logger.notice("took the mic")
        taken = name
        isTaken = true
        arm()
        schedulePollIfNeeded()
    }

    public func letGo() {
        guard isTaken else { return }
        isTaken = false
        // It has had its time to start recording, or nearly.
        if phase == .armed { scheduleArm(after: min(armGrace, 0.4)) }
        check()
    }

    /// Whether an app has recorded from the device and is no longer doing so,
    /// as far as is known. It is looked at twice a second.
    var hasStopped: Bool {
        phase == .active && !isRecording
    }

    /// The same, after another look.
    func checkStopped(_ done: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard phase == .active else { return done(false) }
        audio.refresh { [self] in done(hasStopped) }
    }

    private var isDeviceDefault: Bool {
        audio.defaultInputName().map { $0 == managed } ?? false
    }

    private var managed: String? { deviceName() ?? taken }

    /// Whether any app that counts is recording.
    private var isRecording: Bool {
        audio.capturingInputBundleIdentifiers().contains { identifier in
            if identifier.hasPrefix(Self.wisprFlow) { return true }
            guard let recordingBefore else { return false }
            return !recordingBefore.contains(identifier) && !ignored.contains { identifier.hasPrefix($0) }
        }
    }

    private func noteWhoRecords() {
        recordingBefore = nil
        handOvers += 1
        audio.refresh { [weak self, handOvers] in
            guard let self, handOvers == self.handOvers else { return }
            recordingBefore = Set(audio.capturingInputBundleIdentifiers())
        }
    }

    private func arm() {
        phase = .armed
        setStatus(.active)
        scheduleArm(after: armGrace)
    }

    /// Looks who is recording, and then acts on it.
    private func check() {
        audio.refresh { [weak self] in self?.evaluate() }
    }

    /// Reconciles the state machine against the last Core Audio readings.
    /// Internal so tests can drive it directly instead of through live listeners.
    func evaluate() {
        guard enabled else { return }
        let isDefault = isDeviceDefault
        if !isDefault, let current = audio.defaultInputName() { usualInput = current }
        defer { schedulePollIfNeeded() }

        switch phase {
        case .idle:
            // Just handed over (or left stale): wait briefly for an app to
            // record, else restore.
            if isDefault, armsItself, isKept() {
                // Nobody handed it over, so there is nothing to wait for.
                if isRecording { phase = .active }
                setStatus(isRecording ? .active : .ready)
            } else if isDefault, armsItself {
                noteWhoRecords()
                arm()
            } else {
                setStatus(.ready)
            }
            if phase == .armed, isRecording { phase = .active }
        case .armed:
            if !isDefault {
                cancelArm()
                phase = .idle
                setStatus(.ready)
            } else if isRecording {
                cancelArm()
                phase = .active
            }
        case .active:
            if !isDefault {
                phase = .idle
                setStatus(.ready)
            } else if !isTaken, !isRecording {
                logger.notice("recording ended")
                if armsItself {
                    restoreDefault()
                    phase = .idle
                } else {
                    leave()
                }
                setStatus(.ready)
                onRecordingEnded?()
            }
        case .leaving:
            if isDefault { restoreOnceStill() } else { phase = .idle }
        }
    }

    private func leave() {
        phase = .leaving
        stillSince = nil
        restoreOnceStill()
    }

    /// Give a closing recorder a moment to reopen without flipping inputs.
    /// An unrelated process that was already listening cannot delay the return.
    private func restoreOnceStill() {
        guard !isRecording else {
            stillSince = nil
            return
        }
        let since = stillSince ?? .now
        stillSince = since
        guard .now - since >= stillness else { return }
        restoreDefault()
        phase = .idle
    }

    /// The hand-off never produced a capture within the grace window — treat it
    /// as a spurious/stale switch and restore. Internal for tests.
    func armTimeoutFired() {
        guard enabled, phase == .armed, !isTaken else { return }
        setStatus(.ready)
        guard armsItself else {
            leave()
            return schedulePollIfNeeded()
        }
        logger.notice("Nothing recorded within the grace window; restoring")
        restoreDefault()
        phase = .idle
    }

    // MARK: Internal

    private func scheduleArm(after grace: TimeInterval) {
        cancelArm()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.armTimeoutFired() }
        }
        armWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + grace, execute: item)
    }

    private func cancelArm() {
        armWorkItem?.cancel()
        armWorkItem = nil
    }

    /// Poll promptly after release, including while the recorder is closing.
    /// Per-process input state has no listener. Nothing runs while idle.
    private var pollWorkItem: DispatchWorkItem?
    private var pollInterval: TimeInterval { !armsItself && !isTaken ? 0.1 : 0.5 }

    private func schedulePollIfNeeded() {
        pollWorkItem?.cancel()
        pollWorkItem = nil
        guard enabled, phase != .idle else { return }
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.check() }
        }
        pollWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval, execute: item)
    }

    private func currentUsualInput() -> String? {
        let currentDefault = audio.defaultInputName()
        return currentDefault != managed ? currentDefault : nil
    }

    private func restoreDefault() {
        let target = usualInput ?? audio.builtInInputName() ?? fallbackInputName
        guard target != managed, !isKept() else { return }
        logger.notice("restoring default input -> \(target, privacy: .public)")
        audio.setDefaultInput(named: target)
    }

    private func setStatus(_ newStatus: Status) {
        guard newStatus != status else { return }
        status = newStatus
    }
}
