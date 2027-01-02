import BarKitDevices
import RotaryDevices
import Testing
import simd

@Suite("POP Phone model")
struct PopPhoneModelTests {
    let parts = DeviceModel.popPhone.parts()

    /// Within a millimetre of the sizes measured from photos.
    @Test("The handset is the size of the real one")
    func size() throws {
        let shell = try #require(parts.first?.mesh.bounds)
        let size = shell.upper - shell.lower
        #expect(abs(size.x - 218) < 1, "length \(size.x)")
        #expect(abs(size.y - 62) < 1, "depth \(size.y)")
        #expect(abs(size.z - 60) < 1, "width \(size.z)")
    }

    @Test("Both ends of the handset match")
    func symmetry() throws {
        let shell = try #require(parts.first?.mesh.bounds)
        #expect(abs(shell.upper.x + shell.lower.x) < 0.1)
        #expect(abs(shell.upper.z + shell.lower.z) < 0.1)
    }

    @Test("The cable leaves at one end, past the light's starting point")
    func cable() {
        let model = DeviceModel.popPhone
        let ends = parts.compactMap { $0.mesh.bounds?.upper.x }
        #expect((ends.max() ?? 0) > Float(-model.reach.lowerBound))
        #expect(parts.compactMap { $0.mesh.bounds?.lower.x }.min() ?? 0 > -110)
    }

    @Test("Every surface has a usable direction")
    func normals() {
        for part in parts {
            #expect(part.mesh.normals.allSatisfy { abs(simd_length($0) - 1) < 0.01 })
        }
    }
}
