import simd

/// What a part is made of. Colours are ordinary sRGB, 0…1.
public struct DeviceFinish: Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    /// 0 is a mirror, 1 is chalk.
    public var roughness: Double
    /// Whether it reflects like metal rather than plastic.
    public var isMetal: Bool
    /// How brightly it lights up once the device is connected; 0 for
    /// anything that is not a lamp.
    public var glow: Double

    public init(
        red: Double, green: Double, blue: Double, roughness: Double, isMetal: Bool = false, glow: Double = 0
    ) {
        self.red = red
        self.green = green
        self.blue = blue
        self.roughness = roughness
        self.isMetal = isMetal
        self.glow = glow
    }

    /// Polished plastic, with sharp reflections.
    public static func gloss(_ red: Double, _ green: Double, _ blue: Double) -> DeviceFinish {
        DeviceFinish(red: red, green: green, blue: blue, roughness: 0.09)
    }

    /// Moulded plastic, with a soft sheen.
    public static func satin(_ red: Double, _ green: Double, _ blue: Double) -> DeviceFinish {
        DeviceFinish(red: red, green: green, blue: blue, roughness: 0.42)
    }

    /// Paint, print, rubber or cloth.
    public static func matte(_ red: Double, _ green: Double, _ blue: Double) -> DeviceFinish {
        DeviceFinish(red: red, green: green, blue: blue, roughness: 0.8)
    }

    public static func metal(_ red: Double, _ green: Double, _ blue: Double) -> DeviceFinish {
        DeviceFinish(red: red, green: green, blue: blue, roughness: 0.24, isMetal: true)
    }

    /// A lamp that is dark on the ghost and lit on the connected device.
    public static func lamp(_ red: Double, _ green: Double, _ blue: Double, glow: Double = 1.6) -> DeviceFinish {
        DeviceFinish(red: red, green: green, blue: blue, roughness: 0.35, glow: glow)
    }

    /// The colour as light, which is what shading adds up.
    var linear: SIMD3<Float> {
        let light = { (value: Double) in
            Float(value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4))
        }
        return SIMD3(light(red), light(green), light(blue))
    }
}
