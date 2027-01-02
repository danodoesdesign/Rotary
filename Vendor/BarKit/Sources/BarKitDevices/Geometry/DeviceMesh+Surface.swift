import simd

extension DeviceMesh {
    /// Any smooth surface, written as a function over the unit square. Its
    /// normals are measured from the function, so reflections stay clean
    /// however few steps are used.
    /// - Parameter facingAway: Pass `true` when the surface comes out facing
    ///   inwards.
    public static func surface(
        _ columns: Int, by rows: Int, facingAway: Bool = false,
        _ point: (_ u: Double, _ v: Double) -> SIMD3<Double>
    ) -> DeviceMesh {
        var mesh = DeviceMesh()
        for row in 0...rows {
            for column in 0...columns {
                let u = Double(column) / Double(columns)
                let v = Double(row) / Double(rows)
                let normal = measuredNormal(point, u, v)
                mesh.add(point(u, v), normal: facingAway ? -normal : normal)
            }
        }
        let width = UInt32(columns + 1)
        for row in 0..<UInt32(rows) {
            for column in 0..<UInt32(columns) {
                let corner = row * width + column
                mesh.addQuad(corner, corner + 1, corner + width + 1, corner + width)
            }
        }
        return mesh
    }

    private static func measuredNormal(
        _ point: (Double, Double) -> SIMD3<Double>, _ u: Double, _ v: Double
    ) -> SIMD3<Double> {
        // Where the surface pinches to a point its slope vanishes; step
        // inwards until there is one.
        for nudge in [0, 0.002, 0.01] {
            let u = min(max(u, nudge), 1 - nudge)
            let v = min(max(v, nudge), 1 - nudge)
            let step = 0.0005
            let across = point(min(u + step, 1), v) - point(max(u - step, 0), v)
            let along = point(u, min(v + step, 1)) - point(u, max(v - step, 0))
            let normal = simd_cross(across, along)
            if simd_length(normal) > 1e-9 { return simd_normalize(normal) }
        }
        return SIMD3(0, 0, 1)
    }

    /// An outline spun around the vertical axis: `x` is the distance from the
    /// axis and `y` the height.
    public static func revolved(_ outline: DeviceOutline, sides: Int = 72) -> DeviceMesh {
        var mesh = DeviceMesh()
        for side in 0...sides {
            let angle = Double(side) / Double(sides) * 2 * .pi
            let (x, z) = (cos(angle), sin(angle))
            for sample in outline.samples {
                mesh.add(
                    SIMD3(sample.point.x * x, sample.point.y, sample.point.x * z),
                    normal: SIMD3(sample.normal.x * x, sample.normal.y, sample.normal.x * z))
            }
        }
        let height = UInt32(outline.samples.count)
        for side in 0..<UInt32(sides) {
            for step in 0..<(height - 1) {
                let corner = side * height + step
                mesh.addQuad(corner, corner + height, corner + height + 1, corner + 1)
            }
        }
        return mesh
    }
}
