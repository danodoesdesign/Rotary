import simd

/// A round hole and the patch of plate around it. Patches that share edges
/// make a whole plate.
public struct DeviceHole: Sendable {
    public var centre: SIMD2<Double>
    public var radius: Double
    /// The patch's corners, anticlockwise around the hole.
    public var patch: [SIMD2<Double>]

    public init(centre: SIMD2<Double>, radius: Double, patch: [SIMD2<Double>]) {
        self.centre = centre
        self.radius = radius
        self.patch = patch
    }

    /// Holes in rows and columns, centred on the origin, on square patches.
    public static func grid(columns: Int, rows: Int, pitch: SIMD2<Double>, radius: Double) -> [DeviceHole] {
        (0..<rows).flatMap { row in
            (0..<columns).map { column in
                let centre = SIMD2(
                    (Double(column) - Double(columns - 1) / 2) * pitch.x,
                    (Double(row) - Double(rows - 1) / 2) * pitch.y)
                let half = pitch / 2
                return DeviceHole(
                    centre: centre, radius: radius,
                    patch: [
                        centre + SIMD2(-half.x, -half.y), centre + SIMD2(half.x, -half.y),
                        centre + SIMD2(half.x, half.y), centre + SIMD2(-half.x, half.y),
                    ])
            }
        }
    }

    /// Holes in rings around the origin, as in a telephone's earpiece.
    /// - Parameters:
    ///   - rings: Each ring's distance from the middle and number of holes.
    ///   - edge: Where the outermost patches end.
    public static func rings(_ rings: [(distance: Double, count: Int)], edge: Double, radius: Double) -> [DeviceHole] {
        rings.enumerated().flatMap { index, ring -> [DeviceHole] in
            let inner = index == 0 ? 0 : (rings[index - 1].distance + ring.distance) / 2
            let outer = index == rings.count - 1 ? edge : (rings[index + 1].distance + ring.distance) / 2
            let polar = { (distance: Double, angle: Double) in SIMD2(cos(angle), sin(angle)) * distance }
            guard ring.count > 1 else {
                return [
                    DeviceHole(
                        centre: .zero, radius: radius,
                        patch: (0..<24).map { polar(outer, Double($0) / 24 * 2 * .pi) })
                ]
            }
            let step = 2 * .pi / Double(ring.count)
            return (0..<ring.count).map { hole in
                let middle = (Double(hole) + Double(index % 2) / 2) * step
                let sweep = (0...4).map { middle + (Double($0) / 4 - 0.5) * step }
                return DeviceHole(
                    centre: polar(ring.distance, middle), radius: radius,
                    patch: sweep.map { polar(outer, $0) } + sweep.reversed().map { polar(inner, $0) })
            }
        }
    }
}
