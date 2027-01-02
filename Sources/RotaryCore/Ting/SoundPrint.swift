/// What a second of near silence is made of: how much of it is low, middling
/// and high, and how much is mains hum. An adapter with something plugged into
/// it can sound different here from one with nothing, even when both are too
/// quiet to hear.
public struct SoundPrint: Codable, Equatable, Sendable {
    /// Where each band starts and the next one ends, in hertz.
    static let bands: [Double] = [80, 160, 320, 640, 1250, 2500, 5000, 8000, 12000, 16000, 20000]
    /// The mains and its first two overtones, measured by themselves.
    static let mains: [Double] = [50, 100, 150]

    /// The bands from low to high and then the mains, in dB.
    public var levels: [Double]

    public init(levels: [Double]) {
        self.levels = levels
    }
}
