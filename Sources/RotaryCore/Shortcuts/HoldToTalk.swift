import Foundation

/// Sends the shortcuts of a handle or a button that is held: something happens
/// when it is squeezed, and it ends when it is let go.
@MainActor
public final class HoldToTalk {
    public enum Action: Equatable, Sendable {
        /// The keys stay down for as long as the handle does.
        case hold(KeyChord)
        /// Keys are pressed once as the handle is squeezed, and once as it is
        /// let go. Either can be missing.
        case press(start: KeyChord?, end: KeyChord?)
    }

    private let keys: any KeyPressing
    private let mic: MicSwap?
    /// Time for the app to see the new microphone before it opens it.
    private let pause: Duration
    private var pending: Task<Void, Never>?
    private var releaseAfterTap = false
    /// What has been started, and has to be stopped.
    private var started: Action?
    package var hex: HexDictation?
    package var canUseHex: () -> Bool = { true }
    private var endDictation: (() -> Void)?

    public init(keys: any KeyPressing, mic: MicSwap?, pause: Duration = .milliseconds(100)) {
        self.keys = keys
        self.mic = mic
        self.pause = pause
    }

    /// - Parameter ready: Also waited for before anything is pressed, such as a
    ///   sound that mustn't be recorded.
    public func squeeze(_ action: Action, once ready: (@MainActor () async -> Void)? = nil) {
        cancel()
        guard keys.isAllowed else { return }
        mic?.take()
        if case .press(start: nil, _) = action {
            // There is nothing to wait for.
            started = action
            return
        }
        guard pause > .zero || ready != nil else { return begin(action) }
        pending = Task { [weak self, pause] in
            try? await Task.sleep(for: pause)
            await ready?()
            guard !Task.isCancelled, let self else { return }
            pending = nil
            guard keys.isAllowed else { return cancel() }
            begin(action)
            if releaseAfterTap { end(isLetGo: true) }
        }
    }

    private func begin(_ action: Action) {
        // Remote and wired actions share a presser with a single held chord.
        // Never steal or release the other device's hold.
        if let held = keys.held {
            switch action {
            case .hold: return
            case .press(let start, let end):
                if start?.overlaps(held) == true || end?.overlaps(held) == true { return }
            }
        }
        if canUseHex(), let end = hex?.begin(action) {
            endDictation = end
            return
        }
        started = action
        switch action {
        case .hold(let chord): keys.press(chord)
        case .press(let start, _): start.map(keys.tap)
        }
    }

    /// A quick tap still counts if the microphone or opening sound isn't
    /// ready yet. A hold released that early must never start dictation.
    public func letGo(finishPendingTap: Bool = false) {
        if finishPendingTap, pending != nil {
            releaseAfterTap = true
            return
        }
        end(isLetGo: true)
    }

    /// Ends whatever the squeeze began, though nobody let go: Rotary quits, or
    /// its settings change. Safe to call at any time.
    public func cancel() {
        end(isLetGo: false)
    }

    private func end(isLetGo: Bool) {
        pending?.cancel()
        pending = nil
        releaseAfterTap = false
        endDictation?()
        endDictation = nil
        let started = started
        self.started = nil
        switch started {
        case nil: break
        case .hold: keys.release()
        case .press(let start, let end):
            // With nothing started, there is nothing to stop.
            guard let end, isLetGo || start != nil else { break }
            // It may have stopped by itself, and another press would start it again.
            if start == end, let mic {
                // Quitting can't wait for another look.
                guard isLetGo else {
                    if !mic.hasStopped { keys.tap(end) }
                    break
                }
                mic.checkStopped { [keys] hasStopped in if !hasStopped { keys.tap(end) } }
            } else {
                keys.tap(end)
            }
        }
        mic?.letGo()
    }
}
