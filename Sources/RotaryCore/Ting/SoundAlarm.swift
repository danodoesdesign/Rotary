import Foundation

/// Wakes whoever waits for the Ting's handle the moment its sound jumps, so
/// that nobody has to keep looking.
public final class SoundAlarm: @unchecked Sendable {
    /// Quicker than anything but a handle, or somebody starting to talk.
    private static let jump: Float = 12
    /// How long it goes on for after a jump, in steps. Telling a let-go takes
    /// a few, and a squeeze after one nobody heard takes half a second.
    private static let lasts = 60

    private let lock = NSLock()
    private var waiting: (turn: Int, resume: CheckedContinuation<Void, Never>)?
    private var turn = 0
    private var last: Float?
    private var livelyFor = 0
    private var hasRung = false

    public init() {}

    /// - Parameter levels: The new levels of the hiss.
    public func hear(_ levels: some Sequence<Float>) {
        let resume = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            var isLively = false
            for level in levels {
                if let last, abs(level - last) >= Self.jump { livelyFor = Self.lasts }
                last = level
                if livelyFor > 0 { (livelyFor, isLively) = (livelyFor - 1, true) }
            }
            guard isLively else { return nil }
            guard let waiting else {
                hasRung = true
                return nil
            }
            self.waiting = nil
            return waiting.resume
        }
        resume?.resume()
    }

    /// Returns after this long, or as soon as something can be heard to happen.
    public func wait(atMost time: Duration) async {
        await withCheckedContinuation { resume in
            let turn = lock.withLock { () -> Int? in
                if hasRung {
                    hasRung = false
                    return nil
                }
                turn += 1
                waiting = (turn, resume)
                return turn
            }
            guard let turn else { return resume.resume() }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + time / .seconds(1)) { [self] in
                let late = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                    guard waiting?.turn == turn else { return nil }
                    defer { waiting = nil }
                    return waiting?.resume
                }
                late?.resume()
            }
        }
    }
}
