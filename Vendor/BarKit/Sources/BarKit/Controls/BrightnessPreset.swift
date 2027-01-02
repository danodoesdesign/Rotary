import Foundation

/// The levels offered when right-clicking a sun beside a `BrightnessSlider`.
public enum BrightnessPreset: CaseIterable, Identifiable, Sendable {
    case lowest
    case quarter
    case half
    case threeQuarters
    case highest

    public var id: Self { self }

    /// How close to a preset the slider must sit, as a fraction of the range,
    /// for the preset to show a checkmark: within one step of ten.
    public static let tolerance: Double = 0.03

    /// The preset's position as a fraction of the slider's range.
    public var fraction: Double {
        switch self {
        case .lowest: 0
        case .quarter: 0.25
        case .half: 0.5
        case .threeQuarters: 0.75
        case .highest: 1
        }
    }

    public var title: String {
        switch self {
        case .lowest: "Lowest"
        case .quarter: "25%"
        case .half: "50%"
        case .threeQuarters: "75%"
        case .highest: "Highest"
        }
    }

    public var systemImage: String {
        switch self {
        case .lowest: "sun.min"
        case .quarter: "sun.min"
        case .half: "sun.max"
        case .threeQuarters: "sun.max"
        case .highest: "sun.max.fill"
        }
    }

    /// Whether a slider at `fraction` of its range counts as being at this preset.
    public func matches(fraction: Double) -> Bool {
        abs(fraction - self.fraction) < Self.tolerance
    }
}
