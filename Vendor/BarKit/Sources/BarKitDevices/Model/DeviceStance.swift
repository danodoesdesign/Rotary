/// How a device is framed on a stage of a given shape, and where it sits in
/// each state. A device shown on both a wide and a narrow stage has two.
public struct DeviceStance: Hashable, Sendable {
    /// Millimetres that must fit across and down the stage.
    public var width: Double
    public var height: Double
    /// The ghost, lying close to the grid.
    public var resting: DevicePlacement
    /// The connected device, held up off it.
    public var hovering: DevicePlacement

    public init(width: Double, height: Double, resting: DevicePlacement, hovering: DevicePlacement) {
        self.width = width
        self.height = height
        self.resting = resting
        self.hovering = hovering
    }
}
