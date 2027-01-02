import simd

/// A device a stage can show: its parts, in millimetres, and how it moves.
///
/// Alongside the built-in Siri Remote, an app can describe its own devices.
///
/// ```swift
/// extension DeviceModel {
///     static let puck = DeviceModel(
///         id: "puck", name: "Puck", axis: SIMD3(0, 1, 0), reach: -30...30,
///         stance: DeviceStance(
///             width: 120, height: 80,
///             resting: DevicePlacement(pitch: 20),
///             hovering: DevicePlacement(pitch: 30, roll: 8, lift: 70))
///     ) {
///         [DevicePart(.slab(.circle(radius: 30), depth: 9, edge: 2), .gloss(0.9, 0.3, 0.1))]
///     }
/// }
/// ```
public struct DeviceModel: Identifiable, Sendable {
    /// Unique per shape: the stage builds each shape once and keeps it.
    public let id: String
    /// What VoiceOver calls it.
    public let name: String
    /// The point the device turns about.
    public var pivot: SIMD3<Double>
    /// The line it turns about, pointing away from its cable.
    public var axis: SIMD3<Double>
    /// How far along the axis, from the pivot, the light runs as the device
    /// turns solid: from where its cable shows to its far end.
    public var reach: ClosedRange<Double>
    public var stance: DeviceStance
    private var narrow: (stance: DeviceStance, widths: ClosedRange<Double>)?

    /// Interpolate the camera framing as a shelf compresses. Geometry, pose,
    /// press animation and the loaded shape all stay with the same model.
    public func adapting(to compact: DeviceStance, over widths: ClosedRange<Double>) -> DeviceModel {
        var copy = self
        copy.narrow = (compact, widths)
        return copy
    }

    func stance(at width: Double) -> DeviceStance {
        guard let (small, widths) = narrow, width < widths.upperBound else { return stance }
        guard width > widths.lowerBound else { return small }
        let t = (width - widths.lowerBound) / (widths.upperBound - widths.lowerBound)
        return DeviceStance(
            width: small.width + t * (stance.width - small.width),
            height: small.height + t * (stance.height - small.height),
            resting: small.resting.toward(stance.resting, t),
            hovering: small.hovering.toward(stance.hovering, t))
    }
    /// How it gives way to a press, if it has a button.
    public var button: DeviceButton?
    /// Makes the pieces. A stage calls it once, off the main thread, the first
    /// time the device is shown.
    public let parts: @Sendable () -> [DevicePart]

    public init(
        id: String, name: String, pivot: SIMD3<Double> = .zero, axis: SIMD3<Double> = SIMD3(0, 1, 0),
        reach: ClosedRange<Double>, stance: DeviceStance, button: DeviceButton? = nil,
        parts: @escaping @Sendable () -> [DevicePart]
    ) {
        self.id = id
        self.name = name
        self.pivot = pivot
        self.axis = simd_normalize(axis)
        self.reach = reach
        self.stance = stance
        self.button = button
        self.parts = parts
    }

    /// The same device framed for another stage.
    public func framed(_ stance: DeviceStance) -> DeviceModel {
        var model = self
        model.narrow = nil
        model.stance = stance
        return model
    }
}
