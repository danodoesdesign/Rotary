import Foundation

/// Where a device is in its motion at one moment.
public struct DevicePose: Equatable, Sendable {
    /// 0 is the resting placement and 1 the hovering one. It goes a little
    /// past 1 as the device settles.
    public var rise: Double = 0
    /// Radians turned about the device's own axis; 0 shows its front.
    public var turn: Double = 0
    /// How much of the device is solid rather than ghost.
    public var solid: Double = 0
    /// Whether it turns solid all at once instead of from its cable up.
    public var fadesEvenly = false
    /// Brightness of the light at the edge where it is turning solid.
    public var spark: Double = 0
    /// Millimetres it is knocked along its axis as the plug goes in.
    public var kick: Double = 0
    /// Millimetres it floats up or down while it hovers.
    public var float: Double = 0

    /// How far a press pushes it, where 1 is as far as a quick one goes. A
    /// little below 0 as it springs back.
    public var push: Double = 0
    /// How far in its button is, 0...1.
    public var press: Double = 0

    public init() {}
}
