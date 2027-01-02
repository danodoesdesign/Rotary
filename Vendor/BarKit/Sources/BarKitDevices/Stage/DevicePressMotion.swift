import Foundation

/// How a press moves a device: a knock that dies away with a little
/// overshoot, and a button that goes in and comes out.
///
/// One spring does it all, so a press that comes while the last is still
/// settling carries on from there. Held, the spring rests part of the way in.
/// Let go, it swings back past its place and settles.
struct DevicePressMotion: Sendable {
    /// How quickly the spring settles, and how quickly it swings, per second.
    private static let (settling, swinging) = (10.0, 20.0)
    /// The speed of a knock that takes it to 1.
    private static let knock = 38.8
    /// How far in it stays while held.
    static let held = 0.45
    /// Seconds until nothing moves any more.
    static let duration: TimeInterval = 0.9
    /// A button is never down for less than this.
    private static let shortest: TimeInterval = 0.075

    private(set) var isHeld = false
    /// The spring, as it was when something last happened to it.
    private var (place, speed) = (0.0, 0.0)
    private var changed = -TimeInterval.infinity
    /// The button: when it went down, from where, and when it may come up.
    private var pressed = -TimeInterval.infinity
    private var from = 0.0
    private var released = -TimeInterval.infinity
    /// Seconds it takes to go in.
    var seconds = 0.045

    mutating func tap(at time: TimeInterval) {
        press(at: time, knock: Self.knock)
        isHeld = false
        released = time
    }

    mutating func hold(at time: TimeInterval) {
        press(at: time, knock: Self.knock * 0.6)
        isHeld = true
        released = .infinity
    }

    mutating func letGo(at time: TimeInterval) {
        guard isHeld else { return }
        carryOn(at: time)
        speed -= Self.knock * 0.22
        isHeld = false
        released = time
    }

    /// Goes straight to where it will end up.
    mutating func settle(isHeld: Bool) {
        let seconds = seconds
        self = DevicePressMotion()
        self.seconds = seconds
        self.isHeld = isHeld
        place = isHeld ? Self.held : 0
        released = isHeld ? .infinity : -.infinity
    }

    private mutating func press(at time: TimeInterval, knock: Double) {
        from = depth(at: time)
        carryOn(at: time)
        speed += knock
        pressed = time
    }

    private mutating func carryOn(at time: TimeInterval) {
        (place, speed) = spring(at: time)
        changed = time
    }

    private func spring(at time: TimeInterval) -> (place: Double, speed: Double) {
        let rest = isHeld ? Self.held : 0
        let t = time - changed
        guard t < Self.duration else { return (rest, 0) }
        let (a, b) = (Self.settling, Self.swinging)
        let start = place - rest
        let other = (speed + a * start) / b
        let fade = exp(-a * t)
        let (c, s) = (cos(b * t), sin(b * t))
        return (
            rest + fade * (start * c + other * s),
            fade * ((other * b - a * start) * c - (start * b + a * other) * s)
        )
    }

    // MARK: What to show

    /// How far the device is pushed: up to about 1, and a little below 0 as it
    /// springs back.
    func push(at time: TimeInterval) -> Double {
        spring(at: time).place
    }

    /// How far in the button is, 0...1.
    func depth(at time: TimeInterval) -> Double {
        let age = max(time - pressed, 0)
        let rise = min(age / seconds, 1)
        let risen = from + (1 - from) * rise
        // It has to be seen to go in, however short the press.
        let out = min(max(min(time - released, age - max(Self.shortest, seconds)) / (seconds * 1.9), 0), 1)
        return risen * (1 - out * out * (3 - 2 * out))
    }

    func isMoving(at time: TimeInterval) -> Bool {
        time - changed < Self.duration
    }
}
