import BarKitDevices
import RotaryDevices
import Testing
import simd

@Suite("The models of the Ting and the FX-MIC")
struct TingModelShapeTests {
    private static let ting = DeviceModel.ting.parts()
    private static let fxMic = DeviceModel.fxMic.parts()

    @Test("The body is the size its maker gives", arguments: [(ting, 2), (fxMic, 3)])
    func body(parts: [DevicePart], cover: Int) throws {
        // The shell comes first, with the hinge behind it.
        let shell = try #require(parts.first?.mesh.bounds)
        #expect(abs(shell.upper.x - shell.lower.x - 56) < 0.1)
        #expect(abs(shell.upper.y - shell.lower.y - 88) < 0.1)
        let cover = try #require(parts[cover].mesh.bounds)
        #expect(abs(cover.upper.z - 8) < 0.5)
        #expect(abs(cover.lower.y + 44) < 0.1)
    }

    @Test("The handle, buttons and clip stand out as far as measured", arguments: [ting, fxMic])
    func sides(parts: [DevicePart]) throws {
        let bounds = try #require(parts.map(\.mesh).reduce(DeviceMesh(), +).bounds)
        #expect(abs(bounds.lower.x + 28 + 12.4) < 1)
        #expect(abs(bounds.upper.x - 28 - 4) < 0.1)
        #expect(abs(bounds.lower.z + 8 + 14.5) < 1.5)
    }

    @Test("One red and one white light come on, and the light runs from the cable up", arguments: [ting, fxMic])
    func lights(parts: [DevicePart]) {
        let lamps = parts.filter { $0.finish.glow > 0 }
        #expect(lamps.count == 2)
        #expect(DeviceModel.ting.axis.y == 1)
    }

    @Test("Squeezed, only the handle moves, and ends nearly level with the body", arguments: [DeviceModel.ting, .fxMic])
    func handle(model: DeviceModel) throws {
        let pressed = model.parts().filter(\.isPressed)
        #expect(pressed.count == 1)
        let button = try #require(model.button)
        let handle = try #require(pressed.first?.mesh)
        let squeezed = handle.moved(-button.hinge.x, -button.hinge.y, 0).turned(button.swing, about: SIMD3(0, 0, 1))
            .moved(button.hinge.x, button.hinge.y, 0)
        let sticksOut = -28 - Double(try #require(squeezed.bounds).lower.x)
        #expect(sticksOut > 1.5 && sticksOut < 6, "it sticks out \(sticksOut)")
        #expect(squeezed.bounds!.upper.x < 28 && squeezed.bounds!.upper.y < 44, "and stays inside otherwise")
    }

    @Test("Its cable runs off every stage it is shown on", arguments: [ting, fxMic])
    func cable(parts: [DevicePart]) throws {
        let ends = parts.compactMap { part in part.mesh.bounds.map { Double($0.lower.y) } }
        let lowest = try #require(ends.min())
        #expect(lowest < -DeviceModel.ting.stance.height / 2 - 20)
    }

    @Test("The FX-MIC's flat front covers the Ting's, and faces forward")
    func front() throws {
        let plate = Self.fxMic[1].mesh
        let bounds = try #require(plate.bounds)
        #expect(abs(bounds.upper.x - 28) < 0.01 && abs(bounds.lower.x + 28) < 0.01)
        #expect(abs(bounds.upper.y - 44) < 0.01 && abs(bounds.lower.y + 4) < 0.01)
        #expect(abs(bounds.upper.z - 8) < 0.01)
        // Every flat piece at the very front looks at you.
        let front = zip(plate.positions, plate.normals).filter { abs($0.0.z - 8) < 0.001 && abs($0.1.z) > 0.9 }
        #expect(front.allSatisfy { $0.1.z > 0 })
    }

    @Test("Every surface has a usable direction", arguments: [ting, fxMic])
    func normals(parts: [DevicePart]) {
        for part in parts {
            #expect(part.mesh.normals.allSatisfy { abs(simd_length($0) - 1) < 0.01 })
        }
    }
}
