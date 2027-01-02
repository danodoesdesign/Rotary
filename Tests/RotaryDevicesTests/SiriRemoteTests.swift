import AppKit
import RotaryDevices
import Testing
import simd

@testable import BarKitDevices

@Suite("Siri Remote shape and finishes")
struct SiriRemoteTests {
    @Test("The seam separates the touch surface and the glass, with the key caps above both")
    func shape() throws {
        let parts = DeviceModel.siriRemote.parts()
        let body = try #require(parts.first?.mesh.bounds)
        #expect(abs(body.upper.x - body.lower.x - 38) < 0.1)
        #expect(abs(body.upper.y - body.lower.y - 124) < 0.1)
        let glass = try #require(parts[2].mesh.bounds)
        let touch = try #require(parts[3].mesh.bounds)
        let caps = try #require(parts[6].mesh.bounds)
        #expect(abs(touch.upper.z - body.lower.z - 6.3) < 0.1)
        #expect(touch.lower.y > glass.upper.y)
        #expect(abs(touch.lower.y - 7.9) < 0.1)
        #expect(caps.upper.y > touch.lower.y)
        #expect(caps.lower.y < glass.upper.y)
        #expect(!parts[6].mesh.positions.contains { (6.6...9.0).contains($0.y) })
        #expect(caps.upper.z > glass.upper.z)
        #expect(parts[2].finish.roughness < parts[3].finish.roughness)
        for part in parts {
            let mesh = part.mesh
            #expect(!mesh.positions.isEmpty && mesh.positions.count == mesh.normals.count)
            #expect(mesh.normals.allSatisfy { abs(simd_length($0) - 1) < 0.01 })
            #expect(mesh.triangles.allSatisfy { Int($0) < mesh.positions.count })
        }
    }

    @Test("All six marks match the MLLC2 front view at the scale of the body")
    func printedSizes() throws {
        let marks = DeviceModel.siriRemote.parts()[7].mesh.positions
        // Width and height in Apple's 1600 px product view. The remote
        // itself spans 405 × 1332 px. Measure geometry, independent of zoom.
        let samples: [(Float, Float, Float, Float)] = [
            (-8.35, 15.8, 81, 22), (8.35, 15.8, 48, 35),
            (-8.35, -0.2, 27, 50), (8.35, -0.2, 34, 34),
            (-8.35, -16.2, 45, 23), (8.35, -16.2, 34, 4),
        ]
        for (x, y, width, height) in samples {
            let points = marks.filter { abs($0.x - x) < 6.5 && abs($0.y - y) < 6.5 }
            let first = try #require(points.first)
            let low = points.reduce(first, simd_min)
            let high = points.reduce(first, simd_max)
            #expect(abs((high.x - low.x) * 405 / 38 - width) < 1.5)
            #expect(abs((high.y - low.y) * 1332 / 124 - height) < 1.5)
            #expect(abs((high.x + low.x) / 2 - x) < 0.1)
            #expect(abs((high.y + low.y) / 2 - y) < 0.1)
        }
    }

    /// Optional, using the app's own Metal renderer and materials.
    @Test("Inspect the A1513 from the front, side and back")
    func renders() throws {
        guard let folder = ProcessInfo.processInfo.environment["ROTARY_PREVIEW_PICTURES"] else {
            return
        }
        let render = try #require(DeviceRenderer.shared)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for (name, yaw) in [("front", -5.0), ("side", 63.0), ("back", 171.0)] {
            var model = DeviceModel.siriRemote
            model.stance = DeviceStance(
                width: 69, height: 145, resting: DevicePlacement(),
                hovering: DevicePlacement(pitch: -9, yaw: yaw, roll: -5, lift: 20))
            var pose = DeviceMotion(isConnected: true).pose(at: 0)
            pose.turn = 0
            let image = try #require(
                render.image(
                    of: model, pose: pose, size: CGSize(width: 216, height: 450),
                    scale: 2, isDark: false))
            let rep = NSBitmapImageRep(cgImage: image)
            let png = try #require(rep.representation(using: .png, properties: [:]))
            try png.write(to: URL(filePath: folder).appending(path: "a1513-\(name).png"))
        }
    }
}
