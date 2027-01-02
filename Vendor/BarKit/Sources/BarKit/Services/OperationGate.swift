import Observation

/// Serialises device operations. A user-initiated or automatic operation
/// holds `isWorking`; a background read holds only `isPolling`, so it never
/// shows the loading state. An operation waits for an in-flight poll to
/// finish, and a poll never starts while an operation is running, so a
/// failing poll cannot disconnect the device underneath an operation.
///
/// Operations asked for while one is running are not refused: they wait
/// their turn and run in the order they were asked for, so the menu never
/// needs to grey its controls out while the device is busy.
@Observable
@MainActor
public final class OperationGate<Activity: MenuActivity> {
    public private(set) var isWorking = false
    public private(set) var isPolling = false
    /// What the current operation is, for the header status text and for
    /// dimming the menu during lengthy changes.
    public private(set) var activity: Activity?

    private let clock: any Clock<Duration>
    /// Operations waiting for the one in progress, first asked for first.
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
    }

    /// Waits for any short background read to finish.
    public func awaitIdlePoll() async {
        while isPolling {
            try? await clock.sleep(for: .milliseconds(50))
        }
    }

    /// Runs an operation exclusively. While another operation holds the gate
    /// a queued request waits for it and any earlier requests, then runs; an
    /// unqueued one (automatic work) returns `false` without running, so it
    /// cannot pile up behind what the user asked for.
    @discardableResult
    public func perform(
        _ activity: Activity,
        queued: Bool = true,
        _ operation: () async throws -> Void
    ) async rethrows -> Bool {
        await awaitIdlePoll()
        if isWorking {
            guard queued else { return false }
            await withCheckedContinuation { waiters.append($0) }
        }
        isWorking = true
        self.activity = activity
        defer {
            self.activity = nil
            if waiters.isEmpty {
                isWorking = false
            } else {
                // Hand the gate straight to the next in line; it stays held.
                waiters.removeFirst().resume()
            }
        }
        try await operation()
        return true
    }

    /// Runs a background read. Returns `false` without running it when an
    /// operation or another poll is in progress.
    @discardableResult
    public func poll(_ operation: () async -> Void) async -> Bool {
        guard !isWorking, !isPolling else { return false }
        isPolling = true
        defer { isPolling = false }
        await operation()
        return true
    }

    /// Puts the gate into the busy state without running anything, so a
    /// preview or a test can show the header's spinner and activity text.
    /// For previews and tests only: app code runs its work through
    /// `perform(_:queued:_:)`, which releases the gate when it is done.
    public func assumeBusy(_ activity: Activity) {
        isWorking = true
        self.activity = activity
    }

    /// Clears a state set by `assumeBusy(_:)`. For previews and tests only.
    public func assumeIdle() {
        isWorking = false
        isPolling = false
        activity = nil
    }
}
