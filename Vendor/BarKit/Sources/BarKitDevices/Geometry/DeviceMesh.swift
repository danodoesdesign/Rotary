import simd

/// Triangles with a normal at every corner, in millimetres.
///
/// Build one from the shapes in this folder (a revolved outline, a slab, a
/// tube, a perforated plate, a printed outline, or any surface you can write
/// as a function), move it into place, and give it to a `DevicePart`.
public struct DeviceMesh: Sendable {
    public private(set) var positions: [SIMD3<Float>] = []
    public private(set) var normals: [SIMD3<Float>] = []
    /// Three indices per triangle.
    public private(set) var triangles: [UInt32] = []

    public init() {}

    /// The smallest box around every corner, or `nil` when the mesh is empty.
    public var bounds: (lower: SIMD3<Float>, upper: SIMD3<Float>)? {
        guard let first = positions.first else { return nil }
        return positions.reduce((first, first)) { (simd_min($0.0, $1), simd_max($0.1, $1)) }
    }

    // MARK: Building

    /// Adds a corner and returns its index.
    @discardableResult
    mutating func add(_ position: SIMD3<Double>, normal: SIMD3<Double>) -> UInt32 {
        positions.append(SIMD3<Float>(position))
        normals.append(SIMD3<Float>(normal))
        return UInt32(positions.count - 1)
    }

    mutating func addTriangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        triangles.append(contentsOf: [a, b, c])
    }

    mutating func addQuad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
        triangles.append(contentsOf: [a, b, c, a, c, d])
    }

    // MARK: Combining

    public static func + (left: DeviceMesh, right: DeviceMesh) -> DeviceMesh {
        var result = left
        result += right
        return result
    }

    public static func += (left: inout DeviceMesh, right: DeviceMesh) {
        let offset = UInt32(left.positions.count)
        left.positions += right.positions
        left.normals += right.normals
        left.triangles += right.triangles.map { $0 + offset }
    }

    // MARK: Placing

    public func moved(_ x: Double, _ y: Double, _ z: Double) -> DeviceMesh {
        var result = self
        let offset = SIMD3<Float>(SIMD3(x, y, z))
        result.positions = positions.map { $0 + offset }
        return result
    }

    /// Turns the mesh about the origin, anticlockwise when `axis` points at you.
    public func turned(_ degrees: Double, about axis: SIMD3<Double>) -> DeviceMesh {
        var result = self
        let turn = simd_quatf(angle: Float(degrees * .pi / 180), axis: SIMD3<Float>(simd_normalize(axis)))
        result.positions = positions.map { turn.act($0) }
        result.normals = normals.map { turn.act($0) }
        return result
    }

    /// The mirror image across the plane through the origin that `axis` is
    /// square to, for devices whose two ends match.
    public func mirrored(across axis: SIMD3<Double>) -> DeviceMesh {
        var result = self
        let across = SIMD3<Float>(simd_normalize(axis))
        result.positions = positions.map { $0 - 2 * simd_dot($0, across) * across }
        result.normals = normals.map { $0 - 2 * simd_dot($0, across) * across }
        return result
    }
}
