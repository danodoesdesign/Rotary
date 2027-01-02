import simd

extension DeviceMesh {
    /// A plate with real holes in it, flat or bent.
    /// - Parameters:
    ///   - depth: How deep the holes go before their floor.
    ///   - surface: Where a point of the flat plan ends up, and that many
    ///     millimetres below the surface there.
    public static func perforated(
        _ holes: [DeviceHole], sides: Int = 16, depth: Double, facingAway: Bool = false,
        onto surface: (_ plan: SIMD2<Double>, _ depth: Double) -> SIMD3<Double> = { SIMD3($0.x, $0.y, -$1) }
    ) -> DeviceMesh {
        var mesh = DeviceMesh()
        func normal(_ plan: SIMD2<Double>) -> SIMD3<Double> {
            let step = 0.01
            let across = surface(plan + SIMD2(step, 0), 0) - surface(plan - SIMD2(step, 0), 0)
            let along = surface(plan + SIMD2(0, step), 0) - surface(plan - SIMD2(0, step), 0)
            let normal = simd_normalize(simd_cross(across, along))
            return facingAway ? -normal : normal
        }
        for hole in holes {
            let corners = hole.patch.map { corner -> Double in
                let offset = corner - hole.centre
                return atan2(offset.y, offset.x)
            }
            let even = (0..<sides).map { Double($0) / Double(sides) * 2 * .pi - .pi }
            // Spokes through every corner of the patch, or its corners would
            // be cut off.
            let spokes = (even + corners).sorted()
            let floor = mesh.add(surface(hole.centre, depth), normal: normal(hole.centre))
            var first: [UInt32] = []
            var previous: [UInt32] = []
            for spoke in spokes {
                let direction = SIMD2(cos(spoke), sin(spoke))
                let rim = hole.centre + direction * hole.radius
                let edge = hole.centre + direction * reach(from: hole.centre, along: direction, to: hole.patch)
                let wall = simd_normalize(surface(hole.centre, 0) - surface(rim, 0))
                let ring = [
                    mesh.add(surface(edge, 0), normal: normal(edge)),
                    mesh.add(surface(rim, 0), normal: normal(rim)),
                    mesh.add(surface(rim, 0), normal: wall),
                    mesh.add(surface(rim, depth), normal: wall),
                ]
                if first.isEmpty { first = ring } else { join(&mesh, previous, ring, floor) }
                previous = ring
            }
            if !first.isEmpty { join(&mesh, previous, first, floor) }
        }
        return mesh
    }

    private static func join(_ mesh: inout DeviceMesh, _ from: [UInt32], _ to: [UInt32], _ floor: UInt32) {
        mesh.addQuad(from[0], to[0], to[1], from[1])
        mesh.addQuad(from[2], to[2], to[3], from[3])
        mesh.addTriangle(from[3], to[3], floor)
    }

    /// How far a line from inside a patch travels before it leaves.
    private static func reach(
        from centre: SIMD2<Double>, along direction: SIMD2<Double>, to patch: [SIMD2<Double>]
    ) -> Double {
        var nearest = Double.infinity
        for index in patch.indices {
            let start = patch[index] - centre
            let side = patch[(index + 1) % patch.count] - patch[index]
            let across = simd_cross(direction, side).z
            guard abs(across) > 1e-12 else { continue }
            let distance = simd_cross(start, side).z / across
            let position = simd_cross(start, direction).z / across
            if distance > 0, position > -1e-6, position < 1 + 1e-6 { nearest = min(nearest, distance) }
        }
        return nearest.isFinite ? nearest : 0
    }
}
