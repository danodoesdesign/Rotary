import BarKitDevices
import CoreGraphics
import simd

extension DeviceModel {
    /// The teenage engineering EP-2350 Ting FX, in cream, green and orange.
    ///
    /// Modelled in millimetres around the middle of its body, facing z. The
    /// maker gives 88 by 56 by 16; the rest is measured from published photos,
    /// to about half a millimetre on the front and one and a half elsewhere.
    public static let ting = DeviceModel(
        id: "teenage-engineering-ting-fx", name: "Ting FX", pivot: SIMD3(0, 0, -2), reach: -64...44,
        stance: DeviceStance(
            width: 216, height: 124,
            resting: DevicePlacement(pitch: -22, yaw: 14, roll: 8, y: 8, lift: 22),
            hovering: DevicePlacement(pitch: -12, yaw: -14, roll: 12, y: 5, scale: 1.02, lift: 52)),
        button: Ting.squeeze
    ) {
        Ting.parts()
    }
}

/// The Ting's measurements and the shapes made from them, most of which the
/// FX-MIC shares.
enum Ting {
    // MARK: Measurements

    static let width = 56.0
    static let height = 88.0
    /// Half of its depth: the front is at `face` and the back at `-face`.
    static let face = 8.0
    /// Where the shell ends and the two front covers begin.
    static let seam = 5.0
    static let corner = 1.2

    /// The grille takes the top of the front, a slat every four millimetres.
    static let grilleHeight = 48.0
    static let slatEvery = 4.0
    static let slatHeight = 1.85
    static let firstSlat = 0.95
    static let recess = 7.0
    /// The microphone's opening, cut through between the slats.
    static let opening = SIMD2(0.0, 20.0)
    static let openingRadius = 16.0

    // MARK: Finishes

    static let cream = DeviceFinish.satin(0.93, 0.895, 0.84)
    static let white = DeviceFinish.satin(0.92, 0.92, 0.91)
    static let orange = DeviceFinish(red: 0.97, green: 0.26, blue: 0.07, roughness: 0.22)
    static let green = DeviceFinish(red: 0.045, green: 0.32, blue: 0.2, roughness: 0.22)
    static let darkGreen = DeviceFinish.satin(0.09, 0.28, 0.21)
    static let shadow = DeviceFinish.matte(0.06, 0.055, 0.05)

    static let x = SIMD3<Double>(1, 0, 0)
    static let y = SIMD3<Double>(0, 1, 0)
    static let z = SIMD3<Double>(0, 0, 1)

    // MARK: Parts

    static func parts() -> [DevicePart] {
        [
            DevicePart(shell() + grille() + hinge(), cream),
            DevicePart(foam() + gaps(), shadow),
            DevicePart(cover(), white),
            DevicePart(button(down: 68), white),
            DevicePart(button(down: 14) + sleeve(), orange),
            DevicePart(button(down: 34), green),
            DevicePart(handle(), green, isPressed: true),
            DevicePart(clip() + cable(), darkGreen),
            DevicePart(emblems(), DeviceFinish(red: 0.07, green: 0.24, blue: 0.175, roughness: 0.26)),
            DevicePart(ting(), .matte(0.97, 0.27, 0.08)),
            DevicePart(fx(), .matte(0.16, 0.33, 0.22)),
            DevicePart(lights(down: [12, 16, 20, 32, 36, 40]), .gloss(0.26, 0.26, 0.29)),
            DevicePart(lights(down: [8]), .lamp(1, 0.13, 0.08)),
            DevicePart(lights(down: [28]), .lamp(1, 0.97, 0.9)),
        ]
    }

    /// The height of a point given, as the measurements are, down from the top.
    static func down(_ distance: Double) -> Double { height / 2 - distance }

    // MARK: Body

    static func shell() -> DeviceMesh {
        DeviceMesh.slab(
            .rectangle(width: width, height: height, radius: corner), depth: face + seam, edge: 0.6
        ).moved(0, 0, (seam - face) / 2)
    }

    /// The plain cover over the bottom half, with its four corner studs.
    static func cover() -> DeviceMesh {
        typealias Corner = DeviceOutline.Corner
        let (side, half) = (width / 2, (height - grilleHeight) / 2)
        let outline = DeviceOutline(
            corners: [
                Corner(-side, -half, radius: corner), Corner(side, -half, radius: corner),
                Corner(side, half, radius: 0.3), Corner(-side, half, radius: 0.3),
            ],
            closed: true)
        var cover = DeviceMesh.slab(outline, depth: face - seam, edge: 0.35)
            .moved(0, down(grilleHeight) - half, (face + seam) / 2)
        for place in [SIMD2(-24.0, 52.0), SIMD2(24, 52), SIMD2(-24, 84), SIMD2(24, 84)] {
            cover += DeviceMesh.slab(.circle(radius: 2.35), depth: 0.6, edge: 0.14)
                .moved(place.x, down(place.y), face - 0.18)
        }
        return cover
    }

    // MARK: Grille

    private static func grille() -> DeviceMesh {
        let middle = down(grilleHeight / 2)
        var grille = DeviceMesh.slab(
            .rectangle(width: width, height: grilleHeight, radius: 0.3), depth: recess - seam, isOpen: true
        ).moved(0, middle, (recess + seam) / 2)
        var top = height / 2
        for index in 0..<Int(grilleHeight / slatEvery) {
            let slat = down(firstSlat + Double(index) * slatEvery)
            grille += floor(from: slat, to: top) + self.slat(below: slat)
            top = slat - slatHeight
        }
        return grille + floor(from: down(grilleHeight), to: top)
    }

    /// One slat, running the full width, its front edges softened.
    private static func slat(below top: Double) -> DeviceMesh {
        let (half, soft) = (slatHeight / 2, 0.35)
        let middle = top - half
        let depth = face - seam
        // Out along the top, round to the front, down it, and back underneath.
        var slat = DeviceMesh.surface(36, by: 20, facingAway: true) { u, v in
            let part = min(Int(v * 5), 4)
            let along = v * 5 - Double(part)
            let angle = along * .pi / 2
            let edge: SIMD2<Double> =
                switch part {
                case 0: SIMD2((depth - soft) * along, half)
                case 1: SIMD2(depth - soft + soft * sin(angle), half - soft + soft * cos(angle))
                case 2: SIMD2(depth, (half - soft) * (1 - 2 * along))
                case 3: SIMD2(depth - soft + soft * cos(angle), soft - half - soft * sin(angle))
                default: SIMD2((depth - soft) * (1 - along), -half)
                }
            return SIMD3(width * (u - 0.5), middle + edge.y, seam + edge.x)
        }
        // Stop up both ends.
        for side in [-1.0, 1.0] {
            slat += DeviceMesh.slab(.rectangle(width: depth, height: slatHeight, radius: soft), depth: 0.02)
                .turned(side * 90, about: y).moved(side * width / 2, middle, seam + depth / 2)
        }
        return slat
    }

    /// The recessed strip between two slats, with the opening cut out of it.
    private static func floor(from bottom: Double, to top: Double) -> DeviceMesh {
        guard top - bottom > 0.01 else { return DeviceMesh() }
        func edge(_ height: Double) -> Double {
            let away = height - opening.y
            return max(openingRadius * openingRadius - away * away, 0).squareRoot()
        }
        let side = width / 2 - 0.02
        var floor = DeviceMesh()
        for facing in [-1.0, 1.0] {
            floor += DeviceMesh.surface(18, by: 6, facingAway: facing < 0) { u, v in
                let height = bottom + (top - bottom) * v
                return SIMD3(facing * (edge(height) + (side - edge(height)) * u), height, recess)
            }
            guard max(edge(bottom), edge(top)) > 0 else { continue }
            floor += DeviceMesh.surface(2, by: 6, facingAway: facing > 0) { u, v in
                let height = bottom + (top - bottom) * v
                return SIMD3(facing * edge(height), height, recess - (recess - seam) * u)
            }
        }
        return floor
    }

    private static func foam() -> DeviceMesh {
        DeviceMesh.slab(.circle(radius: openingRadius + 0.6), depth: 0.4)
            .moved(opening.x, opening.y, seam + 0.1)
    }

    /// Eight lights down the right of the grille, one in every other strip.
    static func lights(
        down places: [Double], across side: Double = 48 - width / 2, radius: Double = 0.8, height: Double = recess
    ) -> DeviceMesh {
        let lens = DeviceMesh.revolved(
            DeviceOutline(steps: 6) { t in SIMD2(radius * sin(t * .pi / 2), 0.1 + 0.4 * cos(t * .pi / 2)) }, sides: 20
        ).turned(90, about: x)
        return places.reduce(into: DeviceMesh()) { lights, place in
            lights += lens.moved(side, down(place), height)
        }
    }

    // MARK: Sides

    /// The dark lines round the buttons, the handle and the screw holes.
    static func gaps() -> DeviceMesh {
        var gaps = DeviceMesh.slab(.rectangle(width: 9.4, height: 52.5, radius: 0.6), depth: 0.06)
            .turned(-90, about: y).moved(-width / 2, down(37.25), middle)
        for place in [14.0, 34, 68] {
            gaps += DeviceMesh.slab(.circle(radius: 4.3), depth: 0.06)
                .turned(90, about: y).moved(width / 2, down(place), middle)
        }
        for place in [SIMD2(-24.0, 3.6), SIMD2(24, 3.6), SIMD2(24, 44), SIMD2(-24, 84.4), SIMD2(24, 84.4)] {
            gaps += DeviceMesh.slab(.circle(radius: 1.5), depth: 0.06).moved(place.x, down(place.y), -face)
        }
        return gaps
    }

    /// Halfway through the shell, where the buttons and the handle sit.
    private static let middle = (seam - face) / 2

    static func button(down place: Double) -> DeviceMesh {
        typealias Corner = DeviceOutline.Corner
        return DeviceMesh.revolved(
            DeviceOutline(corners: [Corner(0, 4), Corner(4, 4, radius: 0.9), Corner(4, -0.5)]), sides: 48
        ).turned(-90, about: z).moved(width / 2, down(place), middle)
    }

    /// The hand closes on the device from its handle's side. The handle swings
    /// in about its pivot, until it is nearly level with the body.
    static let squeeze = DeviceButton(
        push: SIMD3(4, -0.7, -5), tip: SIMD3(0, 1.5, -1), swing: -11, hinge: SIMD3(-25, -17, middle), seconds: 0.08)

    /// The squeeze handle, at rest: a wedge that swings out from its pivot
    /// near the bottom.
    static func handle() -> DeviceMesh {
        typealias Corner = DeviceOutline.Corner
        let outline = DeviceOutline(
            corners: [
                Corner(-20, -19.4), Corner(-20, 31), Corner(-27.5, 32.4, radius: 4), Corner(-34.4, 30.7, radius: 30),
                Corner(-41, 27.9, radius: 1.5), Corner(-30.1, -9, radius: 40), Corner(-28.9, -19.4, radius: 0.8),
            ],
            closed: true)
        return DeviceMesh.slab(outline, depth: 8.5, edge: 1.1).moved(0, 0, middle)
    }

    // MARK: Back

    /// The cream block the clip hangs from, showing through its notch.
    static func hinge() -> DeviceMesh {
        DeviceMesh.slab(.rectangle(width: 16.6, height: 13.5, radius: 1), depth: 7.4, edge: 0.9)
            .moved(0, down(14.2), -face - 3.6)
    }

    /// The pins the clip's two plates are drawn between: how far down, and how
    /// far behind the back.
    private static let pins = [SIMD2(14.0, 4.4), SIMD2(33.2, 11.1), SIMD2(79.8, 4.6)]
    private static let clipWidth = 43.0
    private static let clipDepth = 5.4

    /// Puts something built around the origin onto a plate of the clip.
    private static func onClip(_ mesh: DeviceMesh, from upper: SIMD2<Double>, to lower: SIMD2<Double>) -> DeviceMesh {
        let lean = atan2(lower.y - upper.y, lower.x - upper.x) * 180 / .pi
        let centre = (upper + lower) / 2
        return mesh.turned(lean, about: x).moved(0, down(centre.x), -face - centre.y)
    }

    static func clip() -> DeviceMesh {
        func plate(width: Double, length: Double, radius: Double) -> DeviceMesh {
            DeviceMesh.slab(.rectangle(width: clipDepth, height: length, radius: radius), depth: width, edge: 0.7)
                .turned(90, about: y)
        }
        let short = simd_distance(pins[0], pins[1])
        let long = simd_distance(pins[1], pins[2])
        let ear = (clipWidth - 17) / 2
        let ears = [-1.0, 1.0].map { side in
            plate(width: ear, length: short + clipDepth, radius: clipDepth / 2)
                .moved(side * (clipWidth - ear) / 2, 0, 0)
        }
        // Between the ears, the plate stops short of the hinge.
        let bridge = plate(width: 21, length: short - 7, radius: 0.6).moved(0, -3.5, 0)
        let upper = onClip(ears[0] + ears[1] + bridge, from: pins[0], to: pins[1])
        let lower = onClip(
            plate(width: clipWidth, length: long + clipDepth, radius: clipDepth / 2), from: pins[1], to: pins[2])
        var studs = DeviceMesh()
        for pin in pins {
            for (side, facing) in [(-1.0, -90.0), (1.0, 90.0)] {
                studs += DeviceMesh.slab(.circle(radius: 1.9, steps: 24), depth: 0.4, edge: 0.12)
                    .turned(facing, about: y).moved(side * clipWidth / 2, down(pin.x), -face - pin.y)
            }
        }
        return upper + lower + studs
    }

    /// The nut and the plug sunk into the clip, drawn as seen from behind.
    static func emblems() -> DeviceMesh {
        let nut = CGMutablePath()
        nut.addLines(
            between: (0..<6).map { side in
                let angle = (Double(side) + 0.5) * .pi / 3
                return CGPoint(x: 8 + 12.4 * cos(angle), y: -1.5 + 12.4 * sin(angle))
            })
        nut.closeSubpath()
        nut.addEllipse(in: CGRect(x: 3, y: -6.5, width: 10, height: 10))
        let plug = CGMutablePath()
        plug.addLines(between: [
            CGPoint(x: -19, y: -26.5), CGPoint(x: -11.5, y: -26.5), CGPoint(x: -11.5, y: -18.7),
            CGPoint(x: -2, y: -18.7),
        ])
        plug.addArc(
            center: CGPoint(x: -2, y: -14.9), radius: 3.8, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
        let corners = [
            (-11.5, -11.1), (-11.5, -3.4), (-19, -3.4), (-19, -13.4), (-16.4, -13.4), (-16.4, -16.6), (-19, -16.6),
        ]
        for (x, y) in corners { plug.addLine(to: CGPoint(x: x, y: y)) }
        plug.closeSubpath()
        let seen = (DeviceMesh.raised(nut) + DeviceMesh.raised(plug)).turned(180, about: y)
        return onClip(seen.moved(0, 6, -clipDepth / 2), from: pins[1], to: pins[2])
    }

    // MARK: Cable

    private static let cableSide = -12.0

    static func sleeve() -> DeviceMesh {
        var sleeve = DeviceMesh.tube(radius: 1.7, sides: 20, steps: 40) { t in
            SIMD3(cableSide, -height / 2 + 0.5 - 17.5 * t, middle)
        }
        for fin in 0..<5 {
            sleeve += DeviceMesh.slab(.rectangle(width: 7.8, height: 7.6, radius: 1.3), depth: 1.95, edge: 0.45)
                .turned(90, about: x).moved(cableSide, -height / 2 - 1.05 - Double(fin) * 4.03, middle)
        }
        return sleeve
    }

    /// Out of the sleeve, then easing over to the line the Ting turns about,
    /// so the cable does not swing round with it.
    static func cable() -> DeviceMesh {
        .tube(radius: 1.2, steps: 70) { t in
            let along = min(max((t - 0.1) / 0.5, 0), 1)
            let ease = along * along * (3 - 2 * along)
            return SIMD3(cableSide * (1 - ease), -height / 2 - 14 - 80 * t, middle)
        }
    }

    // MARK: Lettering

    /// The logo, as the shapes it is drawn from. Its top left corner is the
    /// origin and y runs down.
    private static func ting() -> DeviceMesh {
        func rectangle(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGPath {
            CGPath(
                roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: 0.16, cornerHeight: 0.16,
                transform: nil)
        }
        let n = CGMutablePath()
        n.move(to: CGPoint(x: 8, y: 12.05))
        n.addArc(center: CGPoint(x: 11.02, y: 3.02), radius: 3.02, startAngle: .pi, endAngle: 0, clockwise: false)
        n.addLine(to: CGPoint(x: 14.04, y: 12.05))
        n.addLine(to: CGPoint(x: 12.86, y: 12.05))
        n.addArc(center: CGPoint(x: 11.02, y: 5.96), radius: 1.84, startAngle: 0, endAngle: .pi, clockwise: true)
        n.addLine(to: CGPoint(x: 9.18, y: 12.05))
        n.closeSubpath()

        let g = CGMutablePath()
        let hollow = CGPoint(x: 18.18, y: 6.09)
        g.move(to: CGPoint(x: 21.2, y: 4.88))
        g.addArc(
            center: hollow, radius: 1.95, startAngle: atan2(4.88 - hollow.y, 1.5), endAngle: atan2(0.95, 1.7),
            clockwise: true)
        for point in [(19.8, 6.9), (18.25, 6.9), (18.25, 5.81), (21.2, 5.81)] {
            g.addLine(to: CGPoint(x: point.0, y: point.1))
        }
        g.addArc(center: CGPoint(x: 18.16, y: 9.15), radius: 3.04, startAngle: 0, endAngle: .pi, clockwise: false)
        g.addArc(center: CGPoint(x: 18.16, y: 3.04), radius: 3.04, startAngle: .pi, endAngle: 0, clockwise: false)
        g.closeSubpath()

        let letters = [
            rectangle(0, 0.16, 4.71, 4.17), rectangle(1.75, 4.1, 1.2, 7.95), rectangle(5.7, 0.16, 1.2, 11.89), n, g,
        ]
        return letters.reduce(into: DeviceMesh()) { logo, letter in logo += printed(letter) }
    }

    private static func fx() -> DeviceMesh {
        let strokes = [
            [(22.9, 0.45), (22.9, 3.7)], [(22.9, 0.45), (25.2, 0.45)], [(22.9, 2.05), (24.9, 2.05)],
            [(25.75, 0.45), (28.2, 3.7)], [(28.2, 0.45), (25.75, 3.7)],
        ]
        return strokes.reduce(into: DeviceMesh()) { letters, stroke in
            let line = CGMutablePath()
            line.addLines(between: stroke.map { CGPoint(x: $0.0, y: $0.1) })
            letters += printed(line.copy(strokingWithWidth: 0.3, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
    }

    /// Prints a shape onto the cover.
    /// - Parameter origin: Where the shape's top left corner goes.
    static func printed(_ shape: CGPath, from origin: CGPoint = CGPoint(x: -20.8, y: -11.8)) -> DeviceMesh {
        var onto = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: origin.x, ty: origin.y)
        guard let shape = shape.copy(using: &onto) else { return DeviceMesh() }
        return DeviceMesh.raised(shape, height: 0.06).moved(0, 0, face)
    }
}
