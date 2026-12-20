extension RotaryModel {
    /// A model with a fixed connection state, for the `ConnectionStatusView`
    /// `#Preview`s. Routes through ``preview(_:)`` so it is equally hardware-free
    /// and never reads the user's real preferences or login item.
    static func preview(connected: Bool = false) -> RotaryModel {
        preview(connected ? .connected : .notConnected)
    }
}
