import simd

extension DeviceMesh {
    /// A round cable along a path given as a function over 0…1.
    public static func tube(
        radius: Double, sides: Int = 12, steps: Int, along path: (Double) -> SIMD3<Double>
    ) -> DeviceMesh {
        var mesh = DeviceMesh()
        let step = 1 / Double(max(steps, 1))
        var across = SIMD3<Double>.zero
        for index in 0...steps {
            let t = Double(index) * step
            let forward = simd_normalize(path(min(t + step * 0.1, 1)) - path(max(t - step * 0.1, 0)))
            // Carry the last ring's direction along so the tube never twists.
            if index == 0 {
                across = abs(forward.y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)
            }
            across = simd_normalize(across - forward * simd_dot(across, forward))
            let up = simd_cross(forward, across)
            let centre = path(t)
            for side in 0...sides {
                let angle = Double(side) / Double(sides) * 2 * .pi
                let normal = across * cos(angle) + up * sin(angle)
                mesh.add(centre + normal * radius, normal: normal)
            }
        }
        let width = UInt32(sides + 1)
        for ring in 0..<UInt32(steps) {
            for side in 0..<UInt32(sides) {
                let corner = ring * width + side
                mesh.addQuad(corner, corner + 1, corner + width + 1, corner + width)
            }
        }
        return mesh
    }

    /// A coiled cable along x, starting at `start` with its turns centred on
    /// the x axis.
    /// - Parameters:
    ///   - wire: The cable's own diameter.
    ///   - outside: The diameter of the coil over its turns.
    ///   - pitch: How far apart neighbouring turns are.
    public static func coil(
        wire: Double, outside: Double, pitch: Double, turns: Double, from start: Double, backwards: Bool = false
    ) -> DeviceMesh {
        let radius = (outside - wire) / 2
        let direction: Double = backwards ? -1 : 1
        return tube(radius: wire / 2, sides: 10, steps: Int(turns * 26)) { t in
            let angle = t * turns * 2 * .pi
            return SIMD3(start + direction * t * turns * pitch, radius * cos(angle), radius * sin(angle))
        }
    }
}
