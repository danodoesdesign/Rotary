import Foundation
import RotaryCore

/// Listens to a `PretendTing` the way `AdapterEar` listens to a real adapter.
final class PretendEar: SoundListening, @unchecked Sendable {
    private let ting: PretendTing
    private let tap: AdapterEar.Tap?
    /// Seconds of sound heard each second. Tests are in a hurry.
    private let speed: Double
    private let alarm = SoundAlarm()

    private let lock = NSLock()
    private var sound = HeardSound(sampleRate: PretendTing.sampleRate)
    private var listening: Task<Void, Never>?

    init(_ ting: PretendTing, speed: Double = 1, tap: AdapterEar.Tap? = nil) {
        self.ting = ting
        self.speed = speed
        self.tap = tap
    }

    var heard: HeardSound { lock.withLock { sound } }

    func forget() { lock.withLock { sound.forget() } }

    func wait(atMost time: Duration) async { await alarm.wait(atMost: time) }

    func requestAccess() async -> Bool { true }

    func start(_ device: AudioDevice) async -> Bool {
        stop()
        let task = Task.detached { [weak self, ting, speed] in
            let clock = ContinuousClock()
            let start = clock.now
            var played = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(20))
                guard let self, !Task.isCancelled else { return }
                let elapsed = (clock.now - start) / .seconds(1)
                let count = min(Int(elapsed * speed * PretendTing.sampleRate) - played, 48000)
                guard ting.isAdapterIn, count > 0 else { continue }
                played += count
                hear(ting.next(count))
            }
        }
        lock.withLock {
            sound = HeardSound(sampleRate: PretendTing.sampleRate)
            listening = task
        }
        return true
    }

    func stop() {
        lock.withLock {
            listening?.cancel()
            listening = nil
        }
    }

    private func hear(_ samples: [Float]) {
        let hiss = lock.withLock {
            let new = sound.add(samples)
            return Array(sound.hiss.suffix(new))
        }
        alarm.hear(hiss)
        tap?(samples, 1, PretendTing.sampleRate)
    }
}
