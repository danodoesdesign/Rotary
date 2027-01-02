import CoreGraphics
import RotaryDevices
import Testing
import simd

@testable import BarKitDevices

@Suite("How the devices sit in their panels")
struct DeviceFramingTests {
    /// The panel in the menu, in points.
    private static let panel = CGSize(width: 292, height: 168)
    private static let top = SIMD2<Float>(0, 1)
    private static let left = SIMD2<Float>(-1, 0)
    private static let right = SIMD2<Float>(1, 0)

    /// The points of a shape that stick out furthest, in every direction a
    /// cube has a face, an edge or a corner.
    private func outermost(_ mesh: DeviceMesh) -> [SIMD3<Float>] {
        let steps: [Float] = [-1, 0, 1]
        let directions = steps.flatMap { x in steps.flatMap { y in steps.map { z in SIMD3(x, y, z) } } }
        return directions.filter { $0 != .zero }.compactMap { direction in
            mesh.positions.max { simd_dot($0, direction) < simd_dot($1, direction) }
        }
    }

    /// - Parameter sides: The edges to keep clear of. A cable runs off the rest.
    /// - Returns: The least space there ever is, in points.
    private func leastSpace(around model: DeviceModel, sides: [SIMD2<Float>], panel: CGSize = Self.panel, handsetOnly: Bool = false) -> Float {
        let points = model.parts().prefix(handsetOnly ? 2 : Int.max).flatMap { outermost($0.mesh) }.map { SIMD4($0, 1) }
        let half = SIMD2<Float>(Float(panel.width), Float(panel.height)) / 2
        let motion = DeviceMotion(isConnected: true, arrives: true)
        // Pressed as far as it goes, held, or springing back.
        let presses = [(0.0, 0.0), (1, 1), (DevicePressMotion.held, 1), (-0.21, 0)]
        // Its entrance closely, then every way it can be turned and floating.
        let moments = Array(stride(from: 0, to: 3, by: 0.02)) + Array(stride(from: 3, to: 133, by: 0.25))
        var least = Float.infinity
        for moment in moments {
            var pose = motion.pose(at: moment)
            for press in presses {
                (pose.push, pose.press) = press
                let scene = DeviceScene(model: model, pose: pose, size: panel, isDark: false)
                let toPanel = scene.toClip * scene.toView
                for point in points {
                    let seen = toPanel * point
                    let place = SIMD2(seen.x, seen.y) / seen.w
                    for side in sides {
                        least = min(least, (1 - simd_dot(place, side)) * abs(simd_dot(half, side)))
                    }
                }
            }
        }
        return least
    }

    @Test("Neither Ting is ever cut off while it turns", arguments: ["ting", "fx"])
    func ting(which: String) {
        #expect(leastSpace(around: which == "fx" ? .fxMic : .ting, sides: [Self.top, Self.left, Self.right]) > 3)
    }

    @Test("The POP Phone is never cut off while it turns")
    func popPhone() {
        #expect(leastSpace(around: .popPhone, sides: [Self.top, Self.left]) > 3)
    }

    @Test("The split stage keeps each body in frame through arrival, rotation and presses",
          arguments: [DeviceModel.siriRemote, .ting, .fxMic, .popPhone])
    func paired(_ model: DeviceModel) {
        let phone = model.id == DeviceModel.popPhone.id
        var sides = [Self.top, Self.left, Self.right]
        if phone || model.id == DeviceModel.siriRemote.id { sides.append(-Self.top) }
        let gap = leastSpace(around: model.inDevicePair, sides: sides,
                             panel: CGSize(width: 142, height: 168), handsetOnly: phone)
        #expect(gap > 3, "\(model.name) margin \(gap)")
    }
}
