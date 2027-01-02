import Foundation
import OSLog

/// Re-runs the app's refresh when a trigger says its device may have arrived,
/// so the menu bar item can hide and reappear with the device. A device's
/// control path is not always ready the moment the system reports it, so the
/// refresh is retried up a ladder of growing delays until the app reports a
/// connection or the trigger says there is nothing to find.
@MainActor
public final class DeviceArrivalWatcher {
    /// How many times to refresh after a trigger, and how long to wait first.
    public struct RetryLadder: Sendable {
        public var attempts: Int
        /// The delay before attempt `n` (from 1).
        public var delay: @Sendable (Int) -> Duration
        /// How often to check `isBusy` while waiting for the app to be free.
        public var busyPoll: Duration

        public init(
            attempts: Int = 5,
            delay: @escaping @Sendable (Int) -> Duration = { .seconds(1.5 * Double($0)) },
            busyPoll: Duration = .milliseconds(500)
        ) {
            self.attempts = max(attempts, 1)
            self.delay = delay
            self.busyPoll = busyPoll
        }

        /// Five attempts at 1.5, 3, 4.5, 6, and 7.5 seconds.
        public static let `default` = RetryLadder()
        /// One immediate refresh, for devices that are ready when announced.
        public static let once = RetryLadder(attempts: 1, delay: { _ in .zero })
    }

    /// Set by the owner once it exists; runs after each trigger.
    public var refresh: @MainActor () async -> Void = {}
    /// While `true`, a refresh waits rather than interrupting an operation.
    public var isBusy: @MainActor () -> Bool = { false }
    /// Whether the last refresh found the device; ends the ladder early.
    public var isConnected: @MainActor () -> Bool = { false }
    /// The pending refresh, exposed so tests can await it.
    public private(set) var task: Task<Void, Never>?

    private let trigger: any ArrivalTrigger
    private let clock: any Clock<Duration>
    private let ladder: RetryLadder
    private let logger: Logger

    public init(
        trigger: any ArrivalTrigger,
        clock: any Clock<Duration> = ContinuousClock(),
        ladder: RetryLadder = .default,
        identity: AppIdentity
    ) {
        self.trigger = trigger
        self.clock = clock
        self.ladder = ladder
        logger = identity.logger(category: "arrival")
    }

    public func start() {
        trigger.start { [weak self] in
            self?.signal()
        }
    }

    public func stop() {
        trigger.stop()
        task?.cancel()
        task = nil
    }

    /// Schedules the refresh ladder, replacing any that is pending. The
    /// trigger calls this; tests call it directly.
    public func signal() {
        logger.notice("Device arrival signalled; scheduling refresh")
        task?.cancel()
        let clock = clock
        let ladder = ladder
        task = Task { [weak self] in
            for attempt in 1...ladder.attempts {
                try? await clock.sleep(for: ladder.delay(attempt))
                guard let self, !Task.isCancelled else { return }
                while isBusy() {
                    try? await clock.sleep(for: ladder.busyPoll)
                    guard !Task.isCancelled else { return }
                }
                await refresh()
                if isConnected() || !trigger.shouldRetry {
                    return
                }
            }
        }
    }
}
