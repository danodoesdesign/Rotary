import simd

/// How a device is held up to the viewer.
public struct DevicePlacement: Hashable, Sendable {
    /// Degrees it is tipped towards the viewer.
    public var pitch: Double
    /// Degrees it is turned to its own left.
    public var yaw: Double
    /// Degrees it leans anticlockwise on the screen.
    public var roll: Double
    /// Millimetres from the middle of the stage.
    public var x: Double
    public var y: Double
    public var scale: Double
    /// Millimetres from its middle down to the grid: what its shadow shows.
    public var lift: Double

    public init(
        pitch: Double = 0, yaw: Double = 0, roll: Double = 0, x: Double = 0, y: Double = 0, scale: Double = 1,
        lift: Double = 40
    ) {
        self.pitch = pitch
        self.yaw = yaw
        self.roll = roll
        self.x = x
        self.y = y
        self.scale = scale
        self.lift = lift
    }

    /// Part of the way to another placement, or past it while settling.
    func toward(_ other: DevicePlacement, _ amount: Double) -> DevicePlacement {
        let mix = { (from: Double, to: Double) in from + (to - from) * amount }
        return DevicePlacement(
            pitch: mix(pitch, other.pitch), yaw: mix(yaw, other.yaw), roll: mix(roll, other.roll),
            x: mix(x, other.x), y: mix(y, other.y), scale: mix(scale, other.scale), lift: mix(lift, other.lift))
    }

    var rotation: simd_quatd {
        let turn = { (degrees: Double, axis: SIMD3<Double>) in simd_quatd(angle: degrees * .pi / 180, axis: axis) }
        return turn(roll, SIMD3(0, 0, 1)) * turn(pitch, SIMD3(1, 0, 0)) * turn(yaw, SIMD3(0, 1, 0))
    }
}
