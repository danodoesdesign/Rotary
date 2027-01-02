import Foundation
import Observation

public enum MenuBarStatusPhase: Hashable, Sendable {
    case idle
    case working
    case success
    case failure
}

public enum MenuBarStatusOutcome: Hashable, Sendable {
    case success
    case failure
}

public struct MenuBarStatusSymbols: Hashable, Sendable {
    public let idle: MenuBarSymbol
    public let working: MenuBarSymbol
    public let success: MenuBarSymbol
    public let failure: MenuBarSymbol

    public init(
        idle: MenuBarSymbol,
        working: MenuBarSymbol,
        success: MenuBarSymbol,
        failure: MenuBarSymbol
    ) {
        self.idle = idle
        self.working = working
        self.success = success
        self.failure = failure
    }
}

/// Drives the status item's idle, working, and transient result symbols.
/// Operation tokens prevent a late completion from replacing newer feedback.
@Observable
@MainActor
public final class MenuBarStatusController {
    public struct Operation: Hashable, Sendable {
        fileprivate let owner: UUID
        fileprivate let sequence: UInt64
    }

    public private(set) var phase: MenuBarStatusPhase = .idle

    public var symbol: MenuBarSymbol {
        switch phase {
        case .idle: symbols.idle
        case .working: symbols.working
        case .success: symbols.success
        case .failure: symbols.failure
        }
    }

    public var isWorking: Bool { phase == .working }

    private let symbols: MenuBarStatusSymbols
    private let confirmationDwell: Duration
    private let clock: any Clock<Duration>
    private let owner = UUID()
    private var sequence: UInt64 = 0
    @ObservationIgnored private var resetTask: Task<Void, Never>?

    public init(
        symbols: MenuBarStatusSymbols,
        confirmationDwell: Duration = .seconds(2),
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.symbols = symbols
        self.confirmationDwell = confirmationDwell
        self.clock = clock
    }

    @discardableResult
    public func begin() -> Operation {
        invalidatePendingReset()
        phase = .working
        return Operation(owner: owner, sequence: sequence)
    }

    public func finish(_ outcome: MenuBarStatusOutcome, operation: Operation) {
        guard isCurrent(operation) else { return }
        // A completion token is single-use. Advancing the sequence here makes
        // duplicate or late completions harmless, including after the dwell.
        invalidatePendingReset()
        phase = outcome == .success ? .success : .failure

        let expectedSequence = sequence
        let dwell = confirmationDwell
        let clock = clock
        resetTask = Task { @MainActor [weak self] in
            do {
                try await clock.sleep(for: dwell)
            } catch {
                return
            }
            guard !Task.isCancelled, let self, self.sequence == expectedSequence else { return }
            self.phase = .idle
            self.resetTask = nil
        }
    }

    public func cancel(_ operation: Operation) {
        guard isCurrent(operation) else { return }
        reset()
    }

    public func reset() {
        invalidatePendingReset()
        phase = .idle
    }

    private func invalidatePendingReset() {
        resetTask?.cancel()
        resetTask = nil
        sequence &+= 1
    }

    private func isCurrent(_ operation: Operation) -> Bool {
        operation.owner == owner && operation.sequence == sequence
    }
}
