import Foundation

/// The motion of a device on a stage, as a function of time.
///
/// Disconnected, it is a ghost and perfectly still. When it connects, the plug
/// knocks it, light runs up from the cable turning it solid, and it lifts off
/// the grid in a fast twirl that slows into a steady turn, lingering on its
/// front each time round. Unplugged, it swings back the short way and the
/// light drains out through the cable. A change part way through any of that
/// carries on from wherever the device is.
///
/// A press of its button knocks it back on top of all that, wherever it is in
/// its turn.
///
/// With Reduce Motion it stays put and only fades.
public struct DeviceMotion: Sendable {
    public private(set) var isConnected: Bool
    public private(set) var reducesMotion: Bool

    private var changed: TimeInterval
    private var start: DevicePose
    /// Radians per second it was turning when it last changed.
    private var startSpeed: Double

    /// What its button does to it.
    var press = DevicePressMotion()

    /// Seconds from unplugging until the ghost is still.
    static let returning: TimeInterval = 1.7
    /// Seconds a fade takes with Reduce Motion.
    static let fading: TimeInterval = 0.35
    /// How long after connecting a device counts as settled in: where a stage
    /// that opens on a device it has already shown picks up.
    public static let arrival: TimeInterval = 3

    /// - Parameters:
    ///   - time: The present moment, on the same clock as every later call.
    ///   - arrives: Whether a connected device makes its entrance now rather
    ///     than being found already turning.
    public init(isConnected: Bool, reducesMotion: Bool = false, arrives: Bool = false, at time: TimeInterval = 0) {
        self.isConnected = isConnected
        self.reducesMotion = reducesMotion
        // A ghost has always been one: it has nothing left to finish.
        changed = isConnected ? time - (arrives ? 0 : Self.arrival) : -.infinity
        start = DevicePose()
        start.fadesEvenly = reducesMotion
        startSpeed = 0
    }

    public mutating func setConnected(_ isConnected: Bool, at time: TimeInterval) {
        guard isConnected != self.isConnected else { return }
        if !isConnected { press.letGo(at: time) }
        restart(at: time)
        self.isConnected = isConnected
    }

    public mutating func setReducesMotion(_ reducesMotion: Bool, at time: TimeInterval) {
        guard reducesMotion != self.reducesMotion else { return }
        restart(at: time)
        self.reducesMotion = reducesMotion
    }

    private mutating func restart(at time: TimeInterval) {
        let now = pose(at: time)
        startSpeed = (now.turn - pose(at: time - 0.005).turn) / 0.005
        start = now
        start.turn = remainder(now.turn, 2 * .pi)
        changed = time
    }

    /// Whether the picture is still changing. When it is not, a stage stops
    /// drawing, so a ghost costs nothing.
    public func isMoving(at time: TimeInterval) -> Bool {
        if reducesMotion { return time - changed < Self.fading }
        return isConnected || time - changed < Self.returning || press.isMoving(at: time)
    }

    /// Whether all that is left is the slow turn of a device that has arrived.
    public func isSteady(at time: TimeInterval) -> Bool {
        isConnected && time - changed >= Self.arrival && !press.isMoving(at: time)
    }

    public func pose(at time: TimeInterval) -> DevicePose {
        let elapsed = max(time - changed, 0)
        if reducesMotion { return faded(elapsed) }
        var pose = isConnected ? arriving(elapsed) : leaving(elapsed)
        pose.push = press.push(at: time)
        pose.press = press.depth(at: time)
        return pose
    }

    // MARK: Connected

    private func arriving(_ t: TimeInterval) -> DevicePose {
        var pose = DevicePose()

        // A spring that goes slightly past, so it lands with some weight.
        let (speed, damping) = (6.2, 0.62)
        let swing = speed * (1 - damping * damping).squareRoot()
        let ring = exp(-damping * speed * t) * (cos(swing * t) + damping * speed / swing * sin(swing * t))
        pose.rise = 1 - (1 - start.rise) * ring

        // The twirl: at least a turn and a half, ending on the front.
        let turns = 2 * Double.pi * ((start.turn / (2 * .pi) + 1.6).rounded(.up))
        let quick = 0.36
        let spent = 1 - (1 + t / quick) * exp(-t / quick)
        // The steady turn takes over as the twirl dies away.
        let easeIn = 1.5
        let steady = 2 * Double.pi / 13 * (t - easeIn * (1 - exp(-t / easeIn)))
        pose.turn = start.turn + (turns - start.turn) * spent + steady - 0.5 * sin(steady)

        let light = min(max((t - 0.06) / 0.85, 0), 1)
        pose.solid = start.solid + (1 - start.solid) * smooth(light)
        pose.spark = (1 - start.solid) * sin(.pi * light)
        pose.kick = 8 * exp(-8 * t) * sin(17 * t) * (1 - start.rise)
        pose.float = start.float * exp(-4 * t) + 1.8 * sin(2 * .pi * t / 5.2) * smooth(min(t / 2, 1))
        return pose
    }

    // MARK: Disconnected

    private func leaving(_ t: TimeInterval) -> DevicePose {
        guard t < Self.returning else { return DevicePose() }
        var pose = DevicePose()
        // Stop dead and hurry back: springs with no bounce, let go at the
        // speed the device was turning. The last stretch is blended away so
        // that it is exactly at rest when drawing stops.
        let speed = 6.5
        let decay = exp(-speed * t)
        let landing = 1 - smooth(min(max((t - Self.returning + 0.4) / 0.4, 0), 1))
        pose.rise = start.rise * (1 + speed * t) * decay * landing
        pose.turn = (start.turn + (startSpeed + speed * start.turn) * t) * decay * landing
        pose.float = start.float * decay * landing
        let light = min(t / 0.6, 1)
        pose.solid = start.solid * (1 - smooth(light))
        pose.spark = start.solid * sin(.pi * light) * 0.5
        return pose
    }

    // MARK: Reduce Motion

    private func faded(_ t: TimeInterval) -> DevicePose {
        var pose = DevicePose()
        pose.fadesEvenly = true
        // The same placement in both states: nothing moves.
        pose.rise = 1
        let goal: Double = isConnected ? 1 : 0
        pose.solid = start.solid + (goal - start.solid) * smooth(min(t / Self.fading, 1))
        return pose
    }

    private func smooth(_ x: Double) -> Double {
        x * x * (3 - 2 * x)
    }
}
