import CoreGraphics
import simd

extension DeviceModel {
    /// First generation, A1513. Millimetres, glass towards +z, IR end towards +y.
    /// The key and port dimensions are visual approximations. No white Menu ring.
    public static let siriRemote = DeviceModel(
        id: "apple-siri-remote-a1513", name: "Siri Remote", reach: -62...62,
        stance: DeviceStance(
            width: 113, height: 144,
            resting: DevicePlacement(pitch: -16, yaw: 10, roll: -13, lift: 9),
            hovering: DevicePlacement(pitch: -14, yaw: -12, roll: -17, y: 1, scale: 1.015, lift: 32)),
        // A tap rocks the whole remote. The tag identifies the individual key.
        button: DeviceButton(push: SIMD3(0, 0, -4), tip: SIMD3(3, 1, -1))
    ) {
        SiriRemoteShape.parts()
    }
}

private enum SiriRemoteShape {
    static let aluminium = DeviceFinish(
        red: 0.74, green: 0.75, blue: 0.77, roughness: 0.39, isMetal: true)
    static let glass = DeviceFinish(red: 0.046, green: 0.05, blue: 0.06, roughness: 0.16)
    static let graphite = DeviceFinish.matte(0.024, 0.026, 0.03)
    static let pale = DeviceFinish.matte(0.98, 0.98, 0.99)
    static let xAxis = SIMD3<Double>(1, 0, 0)
    static let yAxis = SIMD3<Double>(0, 1, 0)
    // Apple’s MLLC2 front view, checked against the 2015 iFixit teardown.
    // On a 405 × 1332 px body the row centres are 496, 668 and 840 px
    // from the top. The seam is between Menu and the microphone.
    static let left = -8.35
    static let right = 8.35
    static let top = 15.8
    static let middle = -0.2
    static let bottom = -16.2
    static let keyRadius = 6.38
    static let rockerRadius = 5.82

    static func parts() -> [DevicePart] {
        let shell = DeviceMesh.slab(
            .rectangle(width: 38, height: 124, radius: 6.2), depth: 5.14, edge: 2.46
        )
        .moved(0, 0, -0.58)
        let rim = DeviceMesh.slab(
            .rectangle(width: 37.94, height: 123.94, radius: 6.2), depth: 2.35, edge: 0.62
        )
        .moved(0, 0, 1.08)
        let gasket = DeviceMesh.slab(
            .rectangle(width: 37.15, height: 123.15, radius: 5.86), depth: 0.5, edge: 0.21
        )
        .moved(0, 0, 2.32)
        let deck = panel(from: -61.40, to: 7.75, upper: false)
        let touch = panel(from: 7.90, to: 61.40, upper: true)
        let aperture = DeviceMesh.slab(.rectangle(width: 2.5, height: 0.96, radius: 0.47), depth: 0.04)
            .moved(0, 57.35, 3.155)
        return [
            DevicePart(shell + rim, aluminium),
            DevicePart(gasket + aperture, graphite),
            DevicePart(deck, glass),
            DevicePart(touch, .satin(0.185, 0.19, 0.20)),
            DevicePart(keys(extra: 0.27, depth: 0.16, edge: 0.06, z: 3.18), .metal(0.23, 0.23, 0.24)),
            DevicePart(keys(extra: 0.19, depth: 0.21, edge: 0.1, z: 3.20), graphite),
            DevicePart(keys(extra: 0, depth: 0.78, edge: 0.32, z: 3.39), .satin(0.126, 0.128, 0.135)),
            DevicePart(legends().moved(0, 0, 3.78), pale),
            DevicePart(ports(), graphite),
            DevicePart(back(), .satin(0.28, 0.29, 0.31)),
        ]
    }

    // Square edges meet at the glass seam. Only the two outside corners curve.
    private static func panel(from low: Double, to high: Double, upper: Bool) -> DeviceMesh {
        typealias Corner = DeviceOutline.Corner
        let a = upper ? 0.34 : 5.68
        let b = upper ? 5.68 : 0.34
        let half = 18.40
        let outline = DeviceOutline(
            corners: [
                Corner(-half, low, radius: a), Corner(half, low, radius: a),
                Corner(half, high, radius: b), Corner(-half, high, radius: b),
            ], closed: true)
        return .slab(outline, depth: 0.79, edge: 0.26).moved(0, 0, 2.755)
    }

    private static func keys(extra: Double, depth: Double, edge: Double, z: Double) -> DeviceMesh {
        let r = rockerRadius + extra
        let cap = DeviceMesh.slab(.circle(radius: keyRadius + extra), depth: depth, edge: edge)
        let rocker = DeviceMesh.slab(
            .rectangle(width: r * 2, height: middle - bottom + r * 2, radius: r - 0.01),
            depth: depth, edge: edge)
        return cap.moved(left, top, z) + cap.moved(right, top, z) + cap.moved(left, middle, z)
            + cap.moved(left, bottom, z) + rocker.moved(right, (middle + bottom) / 2, z)
    }

    private static func ports() -> DeviceMesh {
        let lightning = DeviceMesh.slab(
            .rectangle(width: 7.65, height: 1.86, radius: 0.9), depth: 0.54, edge: 0.1
        )
        .turned(90, about: xAxis).moved(0, -61.81, 0.22)
        let screw = DeviceMesh.slab(.circle(radius: 0.48), depth: 0.16).turned(90, about: xAxis)
        let infrared = DeviceMesh.slab(
            .rectangle(width: 16.4, height: 2.34, radius: 1.1), depth: 0.62, edge: 0.21
        )
        .turned(-90, about: xAxis).moved(0, 61.77, 0.17)
        return lightning + infrared + screw.moved(6.7, -61.97, 0.22) + screw.moved(-6.7, -61.97, 0.22)
    }

    private static func centred(_ text: String, height: Double) -> DeviceMesh {
        let mark = DeviceMesh.text(text, font: "HelveticaNeue-Bold", capHeight: height)
        guard let bounds = mark.bounds else { return mark }
        let centre = (bounds.lower + bounds.upper) / 2
        return mark.moved(-Double(centre.x), -Double(centre.y), 0)
    }

    private static func back() -> DeviceMesh {
        let logo = DeviceMesh.text("\u{f8ff}", font: "HelveticaNeue", capHeight: 13.3)
        let centre = logo.bounds.map { ($0.lower + $0.upper) / 2 } ?? .zero
        let mark = logo.moved(-Double(centre.x), 6 - Double(centre.y), 0)
        let slot = DeviceMesh.slab(.rectangle(width: 1.98, height: 0.59, radius: 0.27), depth: 0.08)
            .moved(0, 57.35, 0)
        return (mark + slot + centred("Model A1513", height: 0.84).moved(0, -49, 0))
            .turned(180, about: yAxis).moved(0, 0, -3.15)
    }

    /// The printing is much finer than a toolbar symbol. All strokes have
    /// round ends, including the two pause bars and the ends of the rocker.
    private static func legends() -> DeviceMesh {
        func line(_ path: CGPath, _ width: Double = 0.32) -> DeviceMesh {
            .raised(path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2))
        }
        func segment(_ length: Double, width: Double = 0.34) -> DeviceMesh {
            let x = (length - width) / 2
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -x, y: 0))
            path.addLine(to: CGPoint(x: x, y: 0))
            return line(path, width)
        }
        func vertical(_ length: Double, width: Double = 0.34) -> DeviceMesh {
            segment(length, width: width).turned(90, about: SIMD3(0, 0, 1))
        }
        let screen = CGPath(
            roundedRect: CGRect(x: -2.08, y: -0.91, width: 4.16, height: 2.38),
            cornerWidth: 0.05, cornerHeight: 0.05, transform: nil)
        let tv = line(screen) + segment(1.80, width: 0.31).moved(0, -1.50, 0)
        let capsule = CGPath(
            roundedRect: CGRect(x: -0.6, y: -0.84, width: 1.2, height: 3.20),
            cornerWidth: 0.60, cornerHeight: 0.60, transform: nil)
        let cradle = CGMutablePath()
        cradle.move(to: CGPoint(x: -1.13, y: 0.58))
        cradle.addLine(to: CGPoint(x: -1.13, y: -0.27))
        cradle.addArc(
            center: CGPoint(x: 0, y: -0.27), radius: 1.13, startAngle: .pi, endAngle: 2 * .pi,
            clockwise: false)
        cradle.addLine(to: CGPoint(x: 1.13, y: 0.58))
        let mic =
            DeviceMesh.raised(capsule) + line(cradle, 0.29)
            + vertical(1.03, width: 0.29).moved(0, -1.78, 0)
            + segment(1.82, width: 0.30).moved(0, -2.18, 0)
        let triangle = CGMutablePath()
        triangle.move(to: CGPoint(x: -1.92, y: -0.89))
        triangle.addLine(to: CGPoint(x: -0.28, y: 0))
        triangle.addLine(to: CGPoint(x: -1.92, y: 0.89))
        triangle.closeSubpath()
        let play =
            DeviceMesh.raised(triangle) + line(triangle, 0.38)
            + vertical(2.16, width: 0.36).moved(0.92, 0, 0)
            + vertical(2.16, width: 0.36).moved(1.93, 0, 0)
        let minus = segment(3.20, width: 0.35)
        let plus = minus + vertical(3.20, width: 0.35)
        return menuMark().moved(left, top, 0) + tv.moved(right, top, 0)
            + mic.moved(left, middle, 0) + play.moved(left, bottom, 0)
            + plus.moved(right, middle, 0) + minus.moved(right, bottom, 0)
    }

    // Rounded lettering on the original cap, without the later white ring.
    private static func menuMark() -> DeviceMesh {
        let path = CGMutablePath()
        func stroke(_ points: CGPoint...) { path.addLines(between: points) }
        stroke(
            .init(x: -3.62, y: -0.85), .init(x: -3.62, y: 0.85), .init(x: -2.85, y: -0.50),
            .init(x: -2.07, y: 0.85), .init(x: -2.07, y: -0.85))
        stroke(
            .init(x: -0.36, y: 0.85), .init(x: -1.27, y: 0.85), .init(x: -1.27, y: -0.85),
            .init(x: -0.36, y: -0.85))
        stroke(.init(x: -1.27, y: 0), .init(x: -0.43, y: 0))
        stroke(
            .init(x: 0.42, y: -0.85), .init(x: 0.42, y: 0.85), .init(x: 1.65, y: -0.85),
            .init(x: 1.65, y: 0.85))
        stroke(.init(x: 2.42, y: 0.85), .init(x: 2.42, y: -0.25))
        path.addArc(
            center: .init(x: 3.02, y: -0.25), radius: 0.60, startAngle: .pi, endAngle: 2 * .pi,
            clockwise: false)
        path.addLine(to: .init(x: 3.62, y: 0.85))
        return .raised(
            path.copy(strokingWithWidth: 0.32, lineCap: .round, lineJoin: .round, miterLimit: 2))
    }
}
