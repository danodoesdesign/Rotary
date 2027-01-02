/// One piece of a device: its shape and what it is made of.
public struct DevicePart: Sendable {
    public var mesh: DeviceMesh
    public var finish: DeviceFinish
    /// Whether it is the button: the piece that moves when it is pressed.
    public var isPressed: Bool

    public init(_ mesh: DeviceMesh, _ finish: DeviceFinish, isPressed: Bool = false) {
        self.isPressed = isPressed
        self.mesh = mesh
        self.finish = finish
    }
}
