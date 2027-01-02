import BarKitDevices
import simd

extension DeviceModel {
    /// The Native Union POP Phone, black, with a USB-C cable.
    ///
    /// Modelled in millimetres from measurements of published photos, good to
    /// about 5%. The handset lies along x with its back up and its cable
    /// leaving at the +x end; heights are measured down from the top of its back.
    public static let popPhone = DeviceModel(
        id: "native-union-pop-phone", name: "POP Phone", pivot: SIMD3(0, -PopPhone.axisDepth, 0),
        axis: SIMD3(-1, 0, 0), reach: -150...109,
        stance: DeviceStance(
            width: 304, height: 174,
            resting: DevicePlacement(pitch: -58, yaw: 8, roll: -22, x: -22, y: 8, scale: 1, lift: 34),
            hovering: DevicePlacement(pitch: -50, yaw: -8, roll: -25, x: -22, y: 10, scale: 1.02, lift: 62)),
        button: DeviceButton(push: SIMD3(0, 7, 0), tip: SIMD3(0, 0, 1.5), travel: SIMD3(0, 0.4, 0))
    ) {
        PopPhone.parts()
    }
}

/// The handset's measurements and the shapes made from them.
private enum PopPhone {
    // MARK: Measurements

    /// Down to the line it turns about, midway through its height, where the
    /// coil hangs so that it spins in place.
    static let axisDepth = 31.0
    static let cableDepth = 45.7

    static let backRadius = 225.0
    static let backLength = 172.0
    static let handleWidth = 26.0
    static let handleDepth = 19.5
    static let insideFlat = 86.0
    static let insideCurve = 15.0

    /// The middle of each cup's widest circle, and how far it leans.
    static let cupCentre = SIMD2(79.0, 44.9)
    static let cupLean = 12.4
    static let cupRadius = 30.0
    static let domeHeight = 27.0
    static let bandHeight = 11.0
    static let rimRadius = 27.5
    static let bowlRadius = 23.0
    static let bowlDepth = 7.0

    static let cable = 3.25
    static let coil = 14.0

    // MARK: Finishes

    static let shell = DeviceFinish.gloss(0.045, 0.045, 0.05)
    static let rubber = DeviceFinish.satin(0.085, 0.085, 0.09)

    // MARK: Parts

    static func parts() -> [DevicePart] {
        let earpiece = cup()
        let cups = [1.0, -1.0].map { side in
            earpiece.turned(-side * cupLean, about: SIMD3(0, 0, 1)).moved(side * cupCentre.x, -cupCentre.y, 0)
        }
        return [
            DevicePart(handle() + cups[0] + cups[1], shell),
            DevicePart(button(), .gloss(0.07, 0.07, 0.075), isPressed: true),
            DevicePart(collar() + lead() + spiral(), rubber),
            DevicePart(tag(), .matte(0.06, 0.06, 0.06)),
            DevicePart(wordmark(), .matte(0.92, 0.92, 0.92)),
        ]
    }

    // MARK: Handle

    /// The bar between the cups, whose back runs on over them as a strip that
    /// stands a little proud.
    private static func handle() -> DeviceMesh {
        let around = { (u: Double, v: Double) in section(at: v * 2 - 1, around: u) }
        let bar = DeviceMesh.surface(72, by: 160, around)
        let ends = [1.0, -1.0].map { end in
            DeviceMesh.surface(72, by: 3, facingAway: end < 0) { u, v in
                let edge = section(at: end, around: u)
                let middle = (section(at: end, around: 0.125) + section(at: end, around: 0.625)) / 2
                return simd_mix(edge, middle, SIMD3(repeating: v))
            }
        }
        return bar + ends[0] + ends[1]
    }

    /// A slice across the bar: a rectangle with softened corners, hung between
    /// the curve of the back and the inside face.
    /// - Parameter s: -1 at the earpiece end of the strip, 1 at the cable end.
    private static func section(at s: Double, around u: Double) -> SIMD3<Double> {
        let side: Double = s < 0 ? -1 : 1
        let s = abs(s)

        // The back, running faster where the strip's end is rounded off.
        let end = backLength / 2
        let corner = 4.0
        let finish = 0.94
        var x = s / finish * (end - corner)
        var half = handleWidth / 2
        var drop = 0.0
        if s > finish {
            let angle = (s - finish) / (1 - finish) * .pi / 2
            x = end - corner + corner * sin(angle)
            half += corner * cos(angle) - corner
            let edge = max(x - (end - 2), 0)
            drop = 2 - (4 - edge * edge).squareRoot()
        }
        let top = SIMD2(x, backRadius - (backRadius * backRadius - x * x).squareRoot() + drop)

        // The inside: flat, then curling down into the cup, then out of sight.
        let bottom: SIMD2<Double>
        let flat = insideFlat / 2
        if s < 0.6 {
            bottom = SIMD2(s / 0.6 * flat, handleDepth)
        } else if s < 0.9 {
            let angle = (s - 0.6) / 0.3 * .pi / 2
            bottom = SIMD2(flat + insideCurve * sin(angle), handleDepth + insideCurve * (1 - cos(angle)))
        } else {
            let hidden = (s - 0.9) / 0.1
            bottom = simd_mix(
                SIMD2(flat + insideCurve, handleDepth + insideCurve), SIMD2(end - 1.5, 27), SIMD2(repeating: hidden))
        }

        let height = simd_distance(top, bottom)
        let edge = roundedRectangle(u, half: half, height: height, top: 2, bottom: 2.6)
        let point = top + (bottom - top) * (edge.y / height)
        return SIMD3(side * point.x, -point.y, edge.x)
    }

    /// Once around a rectangle `height` deep: out along the back, down one
    /// side, in along the inside, up the other.
    private static func roundedRectangle(
        _ u: Double, half: Double, height: Double, top: Double, bottom: Double
    ) -> SIMD2<Double> {
        let step = (u - u.rounded(.down)) * 8
        let part = Int(step)
        let t = step - Double(part)
        let angle = t * .pi / 2
        let mix = { (from: Double, to: Double) in from + (to - from) * t }
        switch part {
        case 0, 1:
            let across = mix(Double(part) * 0.5, Double(part) * 0.5 + 0.5) * 2 - 1
            return SIMD2(across * (half - top), 0)
        case 2:
            return SIMD2(half - top + top * sin(angle), top - top * cos(angle))
        case 3:
            return SIMD2(half, mix(top, height - bottom))
        case 4:
            return SIMD2(half - bottom + bottom * cos(angle), height - bottom + bottom * sin(angle))
        case 5:
            return SIMD2(mix(half - bottom, -half + bottom), height)
        case 6:
            return SIMD2(-half + bottom - bottom * sin(angle), height - bottom + bottom * cos(angle))
        default:
            let climb = min(t * 2, 1)
            if climb < 1 { return SIMD2(-half, height - bottom + (top - height + bottom) * climb) }
            let last = (t * 2 - 1) * .pi / 2
            return SIMD2(-half + top - top * cos(last), top - top * sin(last))
        }
    }

    // MARK: Cups

    /// One cup, opening downwards, its widest circle around the origin.
    private static func cup() -> DeviceMesh {
        let dome = DeviceOutline(steps: 28) { t in
            let angle = (1 - t) * .pi / 2
            return SIMD2(cupRadius * cos(angle), domeHeight * sin(angle))
        }
        typealias Corner = DeviceOutline.Corner
        let band = DeviceOutline(corners: [
            Corner(cupRadius, 0), Corner(cupRadius - 0.45, -0.25, radius: 0.1),
            Corner(cupRadius - 0.45, -0.75, radius: 0.1), Corner(cupRadius - 0.1, -1, radius: 0.3),
            Corner(rimRadius, -bandHeight, radius: 1.6), Corner(bowlRadius, -bandHeight, radius: 0.7),
            Corner(bowlRadius - 0.3, bowlHeight(bowlRadius - 0.3)),
        ])
        let slope = DeviceOutline(steps: 6) { t in
            let radius = bowlRadius - 0.3 + (18.9 - bowlRadius + 0.3) * t
            return SIMD2(radius, bowlHeight(radius))
        }
        let holes = DeviceHole.rings(
            [(0, 1), (3.4, 6), (6.8, 12), (10, 20), (13.4, 24), (16.8, 28)], edge: 18.9, radius: 1.1)
        let grille = DeviceMesh.perforated(holes, depth: 1.8, facingAway: true) { plan, depth in
            SIMD3(plan.x, bowlHeight(simd_length(plan)) + depth, -plan.y)
        }
        return .revolved(dome, sides: 96) + .revolved(band, sides: 96) + .revolved(slope, sides: 96) + grille
    }

    /// The bowl's height at a distance from its middle: part of a sphere,
    /// starting a step down from the rim.
    private static func bowlHeight(_ distance: Double) -> Double {
        let depth = bowlDepth - 1.4
        let radius = (bowlRadius * bowlRadius + depth * depth) / (2 * depth)
        let sphere = (radius * radius - distance * distance).squareRoot() - (radius - depth)
        return -bandHeight + 1.4 + sphere
    }

    // MARK: Button

    /// The call button in the middle of the inside face, dished for a thumb.
    private static func button() -> DeviceMesh {
        typealias Corner = DeviceOutline.Corner
        let dish = DeviceOutline(steps: 8) { t in SIMD2(4.9 * t, 0.1 + 0.5 * t * t) }
        let edge = DeviceOutline(corners: [Corner(4.9, 0.6), Corner(5.5, 0.55, radius: 0.35), Corner(5.5, -0.5)])
        let button = DeviceMesh.revolved(dish) + .revolved(edge)
        return button.turned(180, about: SIMD3(1, 0, 0)).moved(0, -handleDepth, 0)
    }

    // MARK: Cable

    private static func collar() -> DeviceMesh {
        typealias Corner = DeviceOutline.Corner
        let outline = DeviceOutline(corners: [
            Corner(cable / 2, 10.4), Corner(2.4, 10.4, radius: 0.5), Corner(2.6, 0),
        ])
        return DeviceMesh.revolved(DeviceOutline(samples: outline.samples), sides: 32)
            .turned(-90, about: SIMD3(0, 0, 1)).moved(108.6, -cableDepth, 0)
    }

    /// Where the cable runs, from the collar down to the line the coil is on.
    private static func path(_ x: Double) -> SIMD3<Double> {
        let along = min(max((x - 120) / 34, 0), 1)
        let ease = along * along * (3 - 2 * along)
        return SIMD3(x, -cableDepth + (cableDepth - axisDepth) * ease, 0)
    }

    private static let tagStart = 125.0
    private static let tagLength = 25.5
    private static let coilStart = 160.0

    private static func lead() -> DeviceMesh {
        // Along the path, then out to the coil's own radius.
        .tube(radius: cable / 2, steps: 60) { t in
            let x = 117 + (coilStart - 117) * t
            let swing = max((x - coilStart + 9) / 9, 0)
            let out = (coil - cable) / 2 * swing * swing * (3 - 2 * swing)
            return path(x) + SIMD3(0, out, 0)
        }
    }

    private static func spiral() -> DeviceMesh {
        DeviceMesh.coil(wire: cable, outside: coil, pitch: cable * 1.06, turns: 22, from: coilStart)
            .moved(0, -axisDepth, 0)
    }

    // MARK: Tag

    /// The maker's cloth tag, wrapped round the cable along one of its edges.
    private static func onTag(_ mesh: DeviceMesh) -> DeviceMesh {
        let middle = tagStart + tagLength / 2
        let lean = atan2(path(middle + 8).y - path(middle - 8).y, 16) * 180 / .pi
        return mesh.moved(0, -3.2, 0).turned(lean, about: SIMD3(0, 0, 1)).moved(middle, path(middle).y, 0)
    }

    private static func tag() -> DeviceMesh {
        onTag(.slab(.rectangle(width: tagLength, height: 11, radius: 0.8), depth: 3.9, edge: 0.7))
    }

    private static func wordmark() -> DeviceMesh {
        let words = DeviceMesh.text("Native Union", capHeight: 2.7)
        guard let bounds = words.bounds else { return words }
        let width = Double(bounds.upper.x - bounds.lower.x)
        let front = words.moved(-width / 2, -2.6, 1.95)
        return onTag(front + front.turned(180, about: SIMD3(1, 0, 0)).moved(0, -2.6, 0))
    }
}
