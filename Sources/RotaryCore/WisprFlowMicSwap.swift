import Foundation
import OSLog

/// Keeps the system microphone on the POP Phone **only while the handset is
/// actually capturing**, and puts the previous microphone back the moment it
/// goes idle.
///
/// This is the robust replacement for the old shell toggle. That toggle guessed
/// "are we in a handset session?" from *which device is currently default*, which
/// inverts whenever a Wispr Flow dictation ends some other way (timeout, Escape):
/// the next button press then restored the normal mic *while* starting Flow, so
/// Flow recorded from the built-in mic. Here the truth comes from Core Audio's
/// per-process capture state for Flow's own processes, so it cannot drift.
/// Other capturers are ignored on purpose: Siri's speech listener and the
/// level meter in Sound settings capture from whatever the default input is,
/// and counting them would keep the handset in charge for ever. The enforced
/// invariant is simply:
///
/// > The POP Phone is the default input only while Flow is recording from it;
/// > otherwise the previous input is restored.
///
/// The handset button (via Karabiner) still does the *forward* switch to the POP
/// Phone before Flow opens the mic; this controller owns the *restore*. It reads
/// only device metadata, so it needs no microphone permission.
@MainActor
public final class WisprFlowMicSwap {
    /// What the Connections UI shows for this integration.
    public enum Status: Equatable, Sendable {
        /// Disabled — the controller isn't managing the mic.
        case off
        /// Enabled and resting: the normal mic is in charge; the handset takes
        /// over automatically while you dictate.
        case ready
        /// The POP Phone is the current input (a handset session is live, or the
        /// hand-off is in flight).
        case active
    }

    public private(set) var status: Status = .off
    /// Invoked on the main actor whenever ``status`` changes, so the model can
    /// republish it. Set by the owner.
    public var onStatusChange: (@MainActor () -> Void)?

    private let audio: any SystemAudioControlling
    private let popName: String
    private let fallbackInputName: String
    /// Bundle identifier prefixes of the app whose capture counts as a
    /// session; Flow's helper processes share its prefix.
    private let capturingBundleIdentifierPrefixes: [String]
    private let armGrace: TimeInterval
    private let logger = Logger(subsystem: "org.example.review.Rotary", category: "micswap")

    /// The last non-handset input we saw as default — the restore target.
    private var lastNonPopDefault: String?

    /// The hand-off lifecycle. `armed` is the brief window after the default
    /// switches to the handset but before Flow has opened it; we must not restore
    /// during it, or we'd yank the mic back before the session starts.
    private enum Phase { case idle, armed, active }
    private var phase: Phase = .idle
    private var enabled = false
    private var armWorkItem: DispatchWorkItem?

    public init(
        audio: any SystemAudioControlling,
        popName: String = PopPhoneIdentifier.audioDeviceName,
        fallbackInputName: String = "MacBook Pro Microphone",
        capturingBundleIdentifierPrefixes: [String] = HandsetConnection.wisprFlow.bundleIdentifiers,
        // Grace between the button switching the mic to the handset and Flow
        // actually opening it. Comfortably above the observed sub-second latency
        // so a slow cold-start never restores the mic mid-hand-off.
        armGrace: TimeInterval = 6.0
    ) {
        self.audio = audio
        self.popName = popName
        self.fallbackInputName = fallbackInputName
        self.capturingBundleIdentifierPrefixes = capturingBundleIdentifierPrefixes
        self.armGrace = armGrace
    }

    public var isEnabled: Bool { enabled }

    /// Turns management on or off. Enabling starts observing Core Audio and
    /// immediately reconciles; disabling stops observing and leaves the mic on a
    /// sane (non-handset) device so nothing is left stranded on the POP Phone.
    public func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        if on {
            lastNonPopDefault = currentNonPopDefault() ?? audio.builtInInputName()
            logger.notice("enabled; restore target = \(self.lastNonPopDefault ?? "none", privacy: .public)")
            audio.startObserving(watchedDeviceNamed: popName) { [weak self] in
                Task { @MainActor in self?.evaluate() }
            }
            evaluate()
        } else {
            cancelArm()
            pollWorkItem?.cancel()
            pollWorkItem = nil
            audio.stopObserving()
            if audio.defaultInputName() == popName { restoreDefault() }
            phase = .idle
            setStatus(.off)
            logger.notice("disabled")
        }
    }

    /// Reconciles the state machine against the current Core Audio readings.
    /// Internal so tests can drive it directly instead of through live listeners.
    func evaluate() {
        guard enabled else { return }
        let currentDefault = audio.defaultInputName()
        if let currentDefault, currentDefault != popName {
            lastNonPopDefault = currentDefault
        }
        let popIsDefault = currentDefault == popName
        // Only Flow's own processes count. The handset device's running flag
        // and the other capturers are deliberately ignored: Siri's listener
        // and the Sound settings meter capture from the default input too.
        let capturing = audio.capturingInputBundleIdentifiers()
        let flowCapturing = capturing.contains { identifier in
            capturingBundleIdentifierPrefixes.contains { identifier.hasPrefix($0) }
        }
        let popRunning = popIsDefault && flowCapturing
        logger.debug(
            "evaluate phase=\(String(describing: self.phase), privacy: .public) default=\(currentDefault ?? "nil", privacy: .public) popDefault=\(popIsDefault) flowCapturing=\(flowCapturing) capturing=\(capturing.joined(separator: ","), privacy: .public)"
        )
        defer { schedulePollIfNeeded() }

        switch phase {
        case .idle:
            if popIsDefault {
                if popRunning {
                    phase = .active
                    setStatus(.active)
                } else {
                    // Just handed to the handset (or left stale) — wait briefly
                    // for capture to begin, else restore.
                    phase = .armed
                    setStatus(.active)
                    scheduleArm()
                }
            } else {
                setStatus(.ready)
            }
        case .armed:
            if !popIsDefault {
                cancelArm()
                phase = .idle
                setStatus(.ready)
            } else if popRunning {
                cancelArm()
                phase = .active
                setStatus(.active)
            }
        case .active:
            if !popIsDefault {
                phase = .idle
                setStatus(.ready)
            } else if !popRunning {
                logger.notice(
                    "Flow stopped capturing; others still capturing: \(capturing.joined(separator: ","), privacy: .public)"
                )
                restoreDefault()
                phase = .idle
                setStatus(.ready)
            }
        }
    }

    /// The hand-off never produced a capture within the grace window — treat it
    /// as a spurious/stale switch and restore. Internal for tests.
    func armTimeoutFired() {
        guard enabled, phase == .armed else { return }
        logger.notice("No Flow capture within the grace window; restoring")
        restoreDefault()
        phase = .idle
        setStatus(.ready)
    }

    // MARK: Internal

    private func scheduleArm() {
        cancelArm()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.armTimeoutFired() }
        }
        armWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + armGrace, execute: item)
    }

    private func cancelArm() {
        armWorkItem?.cancel()
        armWorkItem = nil
    }

    /// Per-process input state has no listener, so while a hand-off is in
    /// flight or a session is live the readings are re-checked every half
    /// second. Nothing runs while idle.
    private var pollWorkItem: DispatchWorkItem?
    private let pollInterval: TimeInterval = 0.5

    private func schedulePollIfNeeded() {
        pollWorkItem?.cancel()
        pollWorkItem = nil
        guard enabled, phase != .idle else { return }
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.evaluate() }
        }
        pollWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval, execute: item)
    }

    private func currentNonPopDefault() -> String? {
        let currentDefault = audio.defaultInputName()
        return currentDefault != popName ? currentDefault : nil
    }

    private func restoreDefault() {
        let target = lastNonPopDefault ?? audio.builtInInputName() ?? fallbackInputName
        guard target != popName else { return }
        logger.notice("restoring default input -> \(target, privacy: .public)")
        audio.setDefaultInput(named: target)
    }

    private func setStatus(_ newStatus: Status) {
        guard newStatus != status else { return }
        status = newStatus
        onStatusChange?()
    }
}
