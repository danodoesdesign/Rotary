import Accelerate

/// Takes the `SoundPrint` of each second of a sound.
public struct SoundPrinter: Sendable {
    private let sums: Sums
    /// Samples waiting for their second to fill up.
    private var waiting: [Float] = []

    public init(sampleRate: Double) {
        sums = Sums(sampleRate: sampleRate)
    }

    /// Adds some sound and returns the prints of the seconds it completed.
    public mutating func add(_ sound: some Collection<Float>) -> [SoundPrint] {
        waiting.append(contentsOf: sound)
        var prints: [SoundPrint] = []
        while waiting.count >= sums.samples {
            prints.append(sums.print(of: Array(waiting.prefix(sums.samples))))
            waiting.removeFirst(sums.samples)
        }
        return prints
    }
}

/// The arithmetic for one sample rate, worked out once. Nothing in it changes
/// afterwards, so copies of a printer can share it.
private final class Sums: @unchecked Sendable {
    let samples: Int
    private let size: Int
    private let window: [Float]
    private let transform: vDSP.FFT<DSPSplitComplex>?
    /// The slots of the transform that add up to each level.
    private let slots: [[Int]]
    private let scale: Double

    init(sampleRate: Double) {
        samples = max(Int(sampleRate.rounded()), 1)
        let order = vDSP_Length(log2(Double(samples)).rounded(.up))
        size = 1 << Int(order)
        window = vDSP.window(
            ofType: Float.self, usingSequence: .hanningDenormalized, count: samples, isHalfWindow: false)
        transform = vDSP.FFT(log2n: order, radix: .radix2, ofType: DSPSplitComplex.self)
        let width = sampleRate / Double(size)
        let pitches = (0..<size / 2).map { Double($0) * width }
        let bands = zip(SoundPrint.bands, SoundPrint.bands.dropFirst()).map { low, high in
            pitches.indices.filter { slot in
                let pitch = pitches[slot]
                guard pitch >= low, pitch < high else { return false }
                // Hum is measured by itself, so its overtones stay out of here.
                let overtone = (pitch / 50).rounded()
                return overtone < 1 || overtone > 20 || abs(pitch - overtone * 50) >= 3
            }
        }
        let mains = SoundPrint.mains.map { hum in pitches.indices.filter { abs(pitches[$0] - hum) < 2 } }
        slots = bands + mains
        // The transform comes out doubled.
        scale = 2 / (4 * Double(size) * window.reduce(0) { $0 + Double($1 * $1) })
    }

    func print(of second: [Float]) -> SoundPrint {
        var padded = vDSP.multiply(second, window)
        padded.append(contentsOf: repeatElement(0, count: size - samples))
        var (real, imaginary) = ([Float](repeating: 0, count: size / 2), [Float](repeating: 0, count: size / 2))
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                guard let realStart = real.baseAddress, let imaginaryStart = imaginary.baseAddress else { return }
                var split = DSPSplitComplex(realp: realStart, imagp: imaginaryStart)
                padded.withUnsafeBytes {
                    vDSP_ctoz([DSPComplex]($0.bindMemory(to: DSPComplex.self)), 2, &split, 1, vDSP_Length(size / 2))
                }
                transform?.forward(input: split, output: &split)
            }
        }
        return SoundPrint(
            levels: slots.map { slots in
                let power = slots.reduce(0.0) { sum, slot in
                    sum + Double(real[slot]) * Double(real[slot]) + Double(imaginary[slot]) * Double(imaginary[slot])
                }
                return 10 * log10(power * scale + 1e-14)
            })
    }
}
