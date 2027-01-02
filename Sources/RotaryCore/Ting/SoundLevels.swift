import Accelerate
import Foundation

/// How loud a sound is every ten milliseconds, in dBFS.
public struct SoundLevels: Sendable {
    /// Lets through what is between 8 and 16 kHz. It is steepest below that, so
    /// that a loud voice, or the radio click, doesn't pass for hiss.
    private struct Band {
        private final class Setup: @unchecked Sendable {
            let raw: vDSP_biquad_Setup
            init?(_ coefficients: [Double]) {
                guard let raw = vDSP_biquad_CreateSetup(coefficients, vDSP_Length(coefficients.count / 5)) else { return nil }
                self.raw = raw
            }
            deinit { vDSP_biquad_DestroySetup(raw) }
        }

        private let setup: Setup
        private var delay = [Float](repeating: 0, count: 14)

        init?(sampleRate: Double) {
            // Butterworth filters, of the eighth order and then the fourth.
            guard sampleRate > 40000,
                let setup = Setup(
                    [
                        (8000, true, 0.5098), (8000, true, 0.6013), (8000, true, 0.9), (8000, true, 2.5629), (16000, false, 0.541), (16000, false, 1.307),
                    ].flatMap {
                        Self.stage(at: $0, isHighPass: $1, sharpness: $2, sampleRate: sampleRate)
                    })
            else { return nil }
            self.setup = setup
        }

        private static func stage(
            at frequency: Double, isHighPass: Bool, sharpness: Double, sampleRate: Double
        ) -> [Double] {
            let angle = 2 * Double.pi * frequency / sampleRate
            let (cosine, alpha) = (cos(angle), sin(angle) / (2 * sharpness))
            let whole = 1 + alpha
            let edge = (isHighPass ? 1 + cosine : 1 - cosine) / 2 / whole
            return [edge, isHighPass ? -2 * edge : 2 * edge, edge, -2 * cosine / whole, (1 - alpha) / whole]
        }

        mutating func pass(_ samples: [Float]) -> [Float] {
            var result = [Float](repeating: 0, count: samples.count)
            vDSP_biquad(setup.raw, &delay, samples, 1, &result, 1, vDSP_Length(samples.count))
            return result
        }
    }
    public static let stepsPerSecond = 100
    /// What complete silence reads as.
    public static let silence: Float = -140

    public private(set) var steps: [Float] = []
    /// The same for the hiss alone, from 8 to 16 kHz: there is little of a
    /// voice there, and nothing of a deep effect ringing on. Complete silence
    /// if the sample rate has no such sounds.
    public private(set) var hiss: [Float] = []

    private let samplesPerStep: Int
    private var power = 0.0
    private var hissPower = 0.0
    private var band: Band?
    private var count = 0
    private var last = (heard: 0.0, kept: 0.0)

    public init(sampleRate: Double) {
        samplesPerStep = max(Int((sampleRate / Double(Self.stepsPerSecond)).rounded()), 1)
        band = Band(sampleRate: sampleRate)
    }

    public mutating func add(_ samples: some Sequence<Float>) {
        let samples = Array(samples)
        let high = band?.pass(samples)
        var start = 0
        while start < samples.count {
            let end = min(start + samplesPerStep - count, samples.count)
            power += passChanges(samples[start..<end])
            if let high { hissPower += Double(vDSP.sumOfSquares(high[start..<end])) }
            count += end - start
            start = end
            guard count == samplesPerStep else { break }
            steps.append(max(Float(10 * log10(power / Double(count) + 1e-14)), Self.silence))
            hiss.append(max(Float(10 * log10(hissPower / Double(count) + 1e-14)), Self.silence))
            (power, hissPower, count) = (0, 0, 0)
        }
    }

    /// Cheap adapters sit a little off centre, which would read as sound; this
    /// lets only changes through.
    /// - Returns: The power of those.
    private mutating func passChanges(_ samples: ArraySlice<Float>) -> Double {
        var (heard, kept, power) = (last.heard, last.kept, 0.0)
        samples.withUnsafeBufferPointer { samples in
            var index = 0
            while index < samples.count {
                let sample = Double(samples[index])
                kept = sample - heard + 0.9987 * kept
                heard = sample
                power += kept * kept
                index += 1
            }
        }
        last = (heard, kept)
        return power
    }

    /// Lets go of the steps so far, without losing count of the next one.
    mutating func forget() {
        steps.removeAll(keepingCapacity: true)
        hiss.removeAll(keepingCapacity: true)
    }

    /// The level of the quietest quarter: what the line falls back to when
    /// nothing is happening on it.
    public static func restingLevel(of steps: some Collection<Float>) -> Float? {
        guard !steps.isEmpty else { return nil }
        let quietest = steps.sorted().prefix(max(50, steps.count / 4))
        let middle = quietest.count / 2
        return quietest.count.isMultiple(of: 2) ? (quietest[middle - 1] + quietest[middle]) / 2 : quietest[middle]
    }
}
