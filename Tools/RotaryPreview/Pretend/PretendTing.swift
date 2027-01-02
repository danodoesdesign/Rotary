import Foundation
import RotaryCore

/// A Ting that isn't there, on an adapter that isn't there either. It makes up
/// the sound that a real one is thought to make: with the handle released, the
/// one that was tried was a flat line at about -84 dBFS.
final class PretendTing: @unchecked Sendable {
    /// It carries the vendor of the plain USB adapters, so Rotary finds it the
    /// way it finds those.
    static let adapter = AudioDevice(
        object: .max, uid: "pretend-adapter", name: "Pretend adapter", model: "Pretend adapter:0D8C:FFFF",
        inputVolume: 0.5)
    static let sampleRate = adapter.sampleRate

    private let lock = NSLock()
    private var plugged = (adapter: false, ting: true)
    private var waiting: [Sound] = []
    private var played = 0
    private let hiss: [Float]
    private var place = 0
    /// How loud the adapter hisses with nothing in it, in dBFS.
    private let emptyLevel: Double

    private static let restingLevel = -84.0

    private struct Sound {
        enum Kind {
            /// Nothing at all, the crack of a plug, the open microphone, or
            /// somebody talking.
            case still, plug, open, word
        }
        let kind: Kind
        let seconds: Double
    }

    init(emptyLevel: Double = -84) {
        self.emptyLevel = emptyLevel
        // Hiss is made once and played round and round: nobody listens to it.
        var random = SystemRandomNumberGenerator()
        hiss = (0..<96000).map { _ in
            let (one, two) = (
                Double.random(in: 1e-12..<1, using: &random), Double.random(in: 0..<1, using: &random)
            )
            return Float((-2 * log(one)).squareRoot() * cos(2 * .pi * two))
        }
    }

    // MARK: Handling it

    var isAdapterIn: Bool {
        get { lock.withLock { plugged.adapter } }
        set { lock.withLock { plugged.adapter = newValue } }
    }

    /// Whether the Ting is in the adapter.
    var isTingIn: Bool {
        get { lock.withLock { plugged.ting } }
        set {
            lock.withLock {
                guard newValue != plugged.ting else { return }
                plugged.ting = newValue
                waiting.append(Sound(kind: .plug, seconds: 0.06))
            }
        }
    }

    /// Squeezes the handle, says this many words and lets go.
    func squeeze(saying words: Int = 2, silentFor seconds: Double = 0.15) {
        lock.withLock {
            guard plugged.ting else { return }
            waiting += [Sound(kind: .still, seconds: 0.7), Sound(kind: .open, seconds: seconds)]
            for _ in 0..<words {
                waiting += [Sound(kind: .word, seconds: 0.35), Sound(kind: .open, seconds: 0.15)]
            }
        }
    }

    /// Lets go of the handle, whatever else was going to be said.
    func letGo() {
        lock.withLock {
            waiting = []
            played = 0
        }
    }

    /// Whether it is still making a sound it was asked for.
    var isBusy: Bool { lock.withLock { !waiting.isEmpty } }

    // MARK: Hearing it

    func next(_ count: Int) -> [Float] {
        lock.withLock {
            let quiet = Self.size(plugged.ting ? Self.restingLevel : emptyLevel)
            return (0..<count).map { _ in
                let noise = hiss[place]
                place = (place + 1) % hiss.count
                guard let sound = waiting.first else { return noise * quiet }
                let time = Double(played) / Self.sampleRate
                played += 1
                if time >= sound.seconds {
                    waiting.removeFirst()
                    played = 0
                }
                switch sound.kind {
                case .still: return noise * quiet
                case .plug: return noise * Self.size(-6) * Float(exp(-time * 120)) + noise * quiet
                case .open: return noise * Self.size(-58)
                case .word:
                    let shape = max(sin(.pi * time / sound.seconds), 0).squareRoot()
                    let voice = (1...5).reduce(0.0) { $0 + sin(2 * .pi * 130 * Double($1) * time) / Double($1) }
                    return Float(voice * shape) * Self.size(-26) + noise * Self.size(-58)
                }
            }
        }
    }

    private static func size(_ level: Double) -> Float { Float(pow(10, level / 20)) }
}
