import Foundation

@testable import RotaryCore

/// An ear that hears whatever a test says, and remembers being opened.
final class FakeEar: SoundListening, @unchecked Sendable {
    private let lock = NSLock()
    private var sound = HeardSound()
    private var openings: [String] = []
    private var isOpen = false
    let isAllowed: Bool
    let opens: Bool
    /// How long it takes to open.
    let delay: Duration

    init(isAllowed: Bool = true, opens: Bool = true, delay: Duration = .zero) {
        self.isAllowed = isAllowed
        self.opens = opens
        self.delay = delay
    }

    var heard: HeardSound { lock.withLock { sound } }
    var isListening: Bool { lock.withLock { isOpen } }
    var opened: [String] { lock.withLock { openings } }

    /// Levels in dBFS, one for every ten milliseconds.
    func hear(_ levels: some Collection<Float>) {
        // A tone, for steady sound would count as silence.
        let samples = levels.flatMap { level in
            (0..<480).map { Float(sin(Double($0) * .pi / 8) * pow(10, Double(level) / 20) * 2.0.squareRoot()) }
        }
        _ = lock.withLock { sound.add(samples) }
    }

    func hear(_ made: MadeUpSound) {
        _ = lock.withLock { sound.add(made.samples) }
    }

    func requestAccess() async -> Bool { isAllowed }
    func start(_ device: AudioDevice) async -> Bool {
        lock.withLock { openings.append(device.uid) }
        // Opening a real device cannot be hurried by cancelling it either.
        await Task.detached { [delay] in try? await Task.sleep(for: delay) }.value
        lock.withLock {
            isOpen = opens
            sound = HeardSound()
        }
        return opens
    }
    func stop() { lock.withLock { isOpen = false } }
    func forget() { lock.withLock { sound.forget() } }
}
