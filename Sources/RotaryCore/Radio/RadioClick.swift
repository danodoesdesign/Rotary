/// The two moments a two-way radio makes a sound: "chhk" as it is squeezed, and
/// a longer hiss, cut off, as it is let go.
public enum RadioClick: CaseIterable, Sendable {
    case squeeze, letGo

    /// Seconds. A shortcut waits for the first, so that one can't be long.
    public var length: Double { self == .squeeze ? 0.06 : 0.136 }
}
