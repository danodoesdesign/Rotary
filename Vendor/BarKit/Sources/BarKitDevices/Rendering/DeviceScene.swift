import CoreGraphics
import simd

/// One frame's numbers for the shader: where the device is, how the stage sees
/// it, and how solid it is. Field for field the `Scene` in `DeviceShader`.
struct DeviceScene {
    /// From the device's millimetres to the stage's, with the eye on z.
    var toView: simd_float4x4
    var toClip: simd_float4x4
    var toModel: simd_float4x4
    /// Where the button goes from its place at rest, and back.
    var pressed: simd_float4x4
    var unpressed: simd_float4x4
    var axis: SIMD4<Float>
    var sweep: SIMD4<Float>
    var look: SIMD4<Float>
    var shadow: SIMD4<Float>

    /// Millimetres from the eye to the middle of the stage: a long lens, so a
    /// small device does not look looming.
    static let eye: Double = 1100
    /// How far the shadow falls across and down for each millimetre of height.
    static let slant = SIMD2<Double>(-0.16, 0.34)

    /// How much smaller a device looks for each millimetre it is pushed away.
    /// The long lens alone would hardly show it.
    static let shrink = 0.007

    init(model: DeviceModel, pose: DevicePose, size: CGSize, isDark: Bool) {
        let stance = model.stance(at: size.width)
        var placement = stance.resting.toward(stance.hovering, pose.rise)
        placement.y += pose.float
        placement.lift = max(placement.lift + pose.float, 1)

        var rotation = placement.rotation * simd_quatd(angle: pose.turn, axis: model.axis)
        var pushed = SIMD3<Double>.zero
        if let button = model.button {
            // Pushed the way the finger goes, whichever way the device faces.
            pushed = rotation.act(button.push * pose.push)
            placement.scale *= 1 + Self.shrink * pushed.z
            placement.lift = max(placement.lift + pushed.z, 1)
            rotation *= button.tipped(pose.push)
        }
        let button = model.button?.moved(pose.press) ?? matrix_identity_double4x4
        pressed = simd_float4x4(button)
        unpressed = simd_float4x4(button.inverse)
        let middle = model.pivot - model.axis * pose.kick
        let offset = SIMD3(placement.x + pushed.x, placement.y + pushed.y, 0) - placement.scale * rotation.act(middle)
        var view = simd_double4x4(rotation)
        view.columns.0 *= placement.scale
        view.columns.1 *= placement.scale
        view.columns.2 *= placement.scale
        view.columns.3 = SIMD4(offset, 1)
        toView = simd_float4x4(view)
        toModel = simd_float4x4(view.inverse)

        // Millimetres either side of the middle, with all of the stance in view.
        let points = SIMD2(Double(max(size.width, 1)), Double(max(size.height, 1)))
        let half = points * max(stance.width / points.x, stance.height / points.y) / 2
        toClip = Self.lens(half: half)

        axis = SIMD4<Float>(SIMD4(model.axis, simd_dot(model.pivot, model.axis) + model.reach.lowerBound))
        sweep = SIMD4<Float>(
            SIMD4(
                max(model.reach.upperBound - model.reach.lowerBound, 1), pose.solid, pose.spark,
                pose.fadesEvenly ? 1 : 0))
        let strength = (isDark ? 0.62 : 0.34) * (0.3 + 0.7 * pose.solid)
        look = SIMD4<Float>(SIMD4(isDark ? 1 : 0, Self.eye, placement.lift, strength))
        let softness = 2.5 + placement.lift * 0.3
        shadow = SIMD4<Float>(
            SIMD4(Self.slant.x, Self.slant.y, softness / (2 * half.x), softness / (2 * half.y)))
    }

    /// Perspective that keeps the plane through the middle of the stage at its
    /// own size.
    private static func lens(half: SIMD2<Double>) -> simd_float4x4 {
        let near = 1 - 450 / eye
        let far = 1 + 700 / eye
        let depth = far / (far - near)
        return simd_float4x4(
            simd_double4x4(
                columns: (
                    SIMD4(1 / half.x, 0, 0, 0),
                    SIMD4(0, 1 / half.y, 0, 0),
                    SIMD4(0, 0, -depth / eye, -1 / eye),
                    SIMD4(0, 0, (1 - near) * depth, 1)
                )))
    }
}

extension simd_float4x4 {
    fileprivate init(_ matrix: simd_double4x4) {
        self.init(
            SIMD4<Float>(matrix.columns.0), SIMD4<Float>(matrix.columns.1), SIMD4<Float>(matrix.columns.2),
            SIMD4<Float>(matrix.columns.3))
    }
}
