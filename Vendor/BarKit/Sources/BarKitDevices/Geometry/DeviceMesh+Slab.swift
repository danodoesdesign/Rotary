import simd

extension DeviceMesh {
    /// A flat piece cut to a closed outline, centred front to back, with
    /// softened edges. The outline must bulge everywhere (a rectangle, a
    /// circle, a wedge), because its faces are filled from the middle.
    /// - Parameters:
    ///   - depth: How thick it is, along z.
    ///   - edge: The radius its front and back edges are rounded by.
    ///   - isOpen: Leaves the front off, for a face made of other pieces, such
    ///     as a perforated plate whose holes would otherwise be stopped up.
    public static func slab(
        _ outline: DeviceOutline, depth: Double, edge: Double = 0, isOpen: Bool = false
    ) -> DeviceMesh {
        let outline = outline.divided(into: 64)
        let half = depth / 2
        let edge = min(max(edge, 0), half)
        let steps = edge > 0 ? 5 : 0
        // Each ring is the outline drawn in by an inset, at a height, leaning
        // from the side towards the face.
        var rings: [(inset: Double, z: Double, lean: Double)] = []
        for index in 0...steps {
            let lean = (1 - Double(index) / Double(max(steps, 1))) * .pi / 2
            rings.append((edge * (1 - cos(lean)), -half + edge * (1 - sin(lean)), -(steps == 0 ? 0 : lean)))
        }
        for ring in rings.reversed() {
            rings.append((ring.inset, -ring.z, -ring.lean))
        }

        var mesh = DeviceMesh()
        for ring in rings {
            for sample in outline.samples {
                let point = sample.point - sample.normal * ring.inset
                let side = sample.normal * cos(ring.lean)
                mesh.add(SIMD3(point.x, point.y, ring.z), normal: SIMD3(side.x, side.y, sin(ring.lean)))
            }
        }
        let width = UInt32(outline.samples.count)
        for ring in 0..<UInt32(rings.count - 1) {
            for step in 0..<(width - 1) {
                let corner = ring * width + step
                mesh.addQuad(corner, corner + 1, corner + width + 1, corner + width)
            }
        }
        mesh += face(outline, inset: edge, z: -half, facing: -1)
        if !isOpen { mesh += face(outline, inset: edge, z: half, facing: 1) }
        return mesh
    }

    /// The flat front or back of a slab, in rings so that shading worked out
    /// at its corners has somewhere to land between the edge and the middle.
    private static func face(_ outline: DeviceOutline, inset: Double, z: Double, facing: Double) -> DeviceMesh {
        var mesh = DeviceMesh()
        let rim = outline.samples.map { $0.point - $0.normal * inset }
        let middle = rim.dropLast().reduce(SIMD2<Double>.zero, +) / Double(max(rim.count - 1, 1))
        let normal = SIMD3(0, 0, facing)
        let stops = [1, 0.94, 0.84, 0.7, 0.56, 0.42, 0.28, 0.14]
        for stop in stops {
            for point in rim {
                let point = middle + (point - middle) * stop
                mesh.add(SIMD3(point.x, point.y, z), normal: normal)
            }
        }
        let centre = mesh.add(SIMD3(middle.x, middle.y, z), normal: normal)
        let width = UInt32(rim.count)
        for ring in 0..<UInt32(stops.count) {
            for step in 0..<(width - 1) {
                let corner = ring * width + step
                if ring == UInt32(stops.count - 1) {
                    mesh.addTriangle(corner, corner + 1, centre)
                } else {
                    mesh.addQuad(corner, corner + 1, corner + width + 1, corner + width)
                }
            }
        }
        return mesh
    }
}
