import Foundation

/// The radios to choose from. The first three are cut from recordings (see
/// `Sounds/SOURCES.md`).
///
/// All of it is below about 4 kHz, where the Ting's handle isn't listened for
/// (see `HandleFollower`), so it can't be taken for one if the Ting picks it up.
public enum RadioSound: String, CaseIterable, Identifiable, Sendable {
    case handheld, fieldRadio, crackly, madeInCode

    public var id: Self { self }

    public var name: String {
        switch self {
        case .handheld: "Handheld"
        case .fieldRadio: "Field radio"
        case .crackly: "Crackly"
        case .madeInCode: "Made in code"
        }
    }

    /// The loudest any of them gets, 0…1. The Mac's volume does the rest.
    static let peak: Float = 0.42

    /// - Returns: The sound, at the rate of the device that plays it.
    public func samples(_ click: RadioClick, sampleRate: Double) -> [Float] {
        let sound = recording(click).map(Self.read) ?? Self.make(click)
        let rate = Self.rate
        guard sampleRate != rate else { return sound }
        return (0..<Int(Double(sound.count) * sampleRate / rate)).map { index in
            let place = Double(index) * rate / sampleRate
            let (before, part) = (Int(place), Float(place - place.rounded(.down)))
            return sound[before] * (1 - part) + (before + 1 < sound.count ? sound[before + 1] : 0) * part
        }
    }

    /// Of the files, and of what is made here.
    private static let rate = 48000.0

    // MARK: Recorded

    /// The files are 16-bit WAV with one channel, and nothing before the sound
    /// but the usual 44 bytes.
    private static let header = 44

    private func recording(_ click: RadioClick) -> [UInt8]? {
        switch (self, click) {
        case (.handheld, .squeeze): PackageResources.handheld_squeeze_wav
        case (.handheld, .letGo): PackageResources.handheld_let_go_wav
        case (.fieldRadio, .squeeze): PackageResources.field_radio_squeeze_wav
        case (.fieldRadio, .letGo): PackageResources.field_radio_let_go_wav
        case (.crackly, .squeeze): PackageResources.crackly_squeeze_wav
        case (.crackly, .letGo): PackageResources.crackly_let_go_wav
        case (.madeInCode, _): nil
        }
    }

    private static func read(_ file: [UInt8]) -> [Float] {
        stride(from: header, to: file.count - 1, by: 2).map { index in
            Float(Int16(bitPattern: UInt16(file[index]) | UInt16(file[index + 1]) << 8)) / 32768
        }
    }

    // MARK: Made here

    /// A switch's dry clunk, then static. No part of it repeats, for that would
    /// be a buzz or a tone.
    private static func make(_ click: RadioClick) -> [Float] {
        let count = Int(click.length * rate)
        // Always the same noise, so it always sounds the same.
        var noise = Noise(state: click == .squeeze ? 0x2F6E_2B1 : 0x1D87_2B4)
        var thud = [Filter(at: 250, isHighPass: true, rate), Filter(at: 1600, isHighPass: false, rate)]
        var thin = [Filter(at: 1100, isHighPass: true, rate), Filter(at: 1100, isHighPass: true, rate)]
        // Two contacts, five thousandths of a second apart.
        let hits = click == .squeeze ? [(0.0005, 14.0), (0.0055, 7.0)] : [(0.0005, 3.0)]
        let hiss = click == .squeeze ? 0.013..<0.057 : 0.004..<0.122
        var (crackle, crackleEnds) = (1.0, 0)
        var samples = (0..<count).map { index in
            let time = Double(index) / rate
            let clunk = hits.reduce(0) { sum, hit in
                time < hit.0 ? sum : sum + hit.1 * exp((hit.0 - time) / 0.0014)
            }
            if index >= crackleEnds {
                // Now and then it spits, never in step.
                crackle = 0.55 + 2.4 * pow(noise.next() * 0.5 + 0.5, 5)
                crackleEnds = index + 20 + Int((noise.next() * 0.5 + 0.5) * 90)
            }
            let isOn = hiss.contains(time)
            let hit = thud.indices.reduce(noise.next() * clunk) { thud[$1].pass($0) }
            let air = thin.indices.reduce(noise.next() * crackle) { thin[$1].pass($0) }
            return hit + (isOn ? air * min((time - hiss.lowerBound) / 0.002, 1) : 0)
        }
        // Last, so that the cut at the end is sharp without being high.
        var low = Array(repeating: Filter(at: 3000, isHighPass: false, rate), count: 5)
        for index in samples.indices { samples[index] = low.indices.reduce(samples[index]) { low[$1].pass($0) } }
        // As loud as the recordings.
        let body = samples[Int(0.02 * rate)..<Int(0.05 * rate)]
        let level = (body.reduce(0) { $0 + $1 * $1 } / Double(body.count)).squareRoot()
        let loudest = samples.map(abs).max() ?? 1
        let gain = min(0.055 / level, Double(peak) / loudest)
        return samples.enumerated().map { index, sample in
            Float(sample * gain * min(Double(index) / 24, 1) * min(Double(count - 1 - index) / 48, 1))
        }
    }

    private struct Noise {
        var state: UInt32

        /// -1…1
        mutating func next() -> Double {
            state = state &* 1_664_525 &+ 1_013_904_223
            return Double(state) / Double(UInt32.max) * 2 - 1
        }
    }

    /// A second-order filter.
    private struct Filter {
        let (b0, b1, a1, a2): (Double, Double, Double, Double)
        var (one, two) = (0.0, 0.0)

        init(at frequency: Double, isHighPass: Bool, _ sampleRate: Double) {
            let angle = 2 * .pi * frequency / sampleRate
            let (cosine, alpha) = (cos(angle), sin(angle) / 2.0.squareRoot())
            b0 = (isHighPass ? 1 + cosine : 1 - cosine) / 2 / (1 + alpha)
            b1 = isHighPass ? -2 * b0 : 2 * b0
            (a1, a2) = (-2 * cosine / (1 + alpha), (1 - alpha) / (1 + alpha))
        }

        mutating func pass(_ value: Double) -> Double {
            let result = b0 * value + one
            (one, two) = (b1 * value - a1 * result + two, b0 * value - a2 * result)
            return result
        }
    }
}
