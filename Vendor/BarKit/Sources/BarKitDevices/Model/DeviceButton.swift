import simd

/// What gives way when somebody presses the button of a device or squeezes its
/// handle. Everything is in the device's own millimetres and axes.
public struct DeviceButton: Hashable, Sendable {
    /// How far the whole device is pushed at the furthest point of a quick
    /// press. While a press is held it stays a little less than half as far in.
    public var push: SIMD3<Double>
    /// Degrees it tips at that point, about each axis through its pivot.
    public var tip: SIMD3<Double>
    /// How far the parts marked as pressed slide in.
    public var travel: SIMD3<Double>
    /// Degrees those parts swing about their hinge.
    public var swing: Double
    /// A point on the hinge, and the way it runs.
    public var hinge: SIMD3<Double>
    public var hingeAxis: SIMD3<Double>
    /// Seconds the parts take to go in. They come out about twice as slowly.
    public var seconds: Double

    public init(
        push: SIMD3<Double> = .zero, tip: SIMD3<Double> = .zero, travel: SIMD3<Double> = .zero, swing: Double = 0,
        hinge: SIMD3<Double> = .zero, hingeAxis: SIMD3<Double> = SIMD3(0, 0, 1), seconds: Double = 0.045
    ) {
        self.push = push
        self.tip = tip
        self.travel = travel
        self.swing = swing
        self.hinge = hinge
        self.hingeAxis = simd_normalize(hingeAxis)
        self.seconds = seconds
    }

    /// Where the pressed parts go, from where they rest.
    func moved(_ depth: Double) -> simd_double4x4 {
        let turn = simd_quatd(angle: swing * depth * .pi / 180, axis: hingeAxis)
        var matrix = simd_double4x4(turn)
        matrix.columns.3 = SIMD4(hinge - turn.act(hinge) + travel * depth, 1)
        return matrix
    }

    /// How the device tips, for how far it is pushed.
    func tipped(_ amount: Double) -> simd_quatd {
        let angles = tip * amount * .pi / 180
        let angle = simd_length(angles)
        return angle < 1e-9 ? simd_quatd(ix: 0, iy: 0, iz: 0, r: 1) : simd_quatd(angle: angle, axis: angles / angle)
    }
}
