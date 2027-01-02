import BarKitDevices
import CoreGraphics
import simd

extension DeviceModel {
    /// The teenage engineering EP-2350 FX-MIC: the Ting in greys, white and
    /// orange, with a perforated front instead of slats.
    ///
    /// Everything but the front, the lettering and one pinhole in the back is
    /// the Ting's. Measured from the maker's own pictures of the two.
    public static let fxMic = DeviceModel(
        id: "teenage-engineering-fx-mic", name: "FX-MIC", pivot: ting.pivot, reach: ting.reach, stance: ting.stance,
        button: Ting.squeeze
    ) {
        FXMic.parts()
    }
}

/// What the FX-MIC has that the Ting has not.
private enum FXMic {
    // MARK: Finishes

    static let body = DeviceFinish.satin(0.79, 0.78, 0.78)
    static let grey = DeviceFinish.satin(0.45, 0.46, 0.475)
    static let white = DeviceFinish.satin(0.92, 0.905, 0.885)
    static let orange = DeviceFinish(red: 0.97, green: 0.28, blue: 0.08, roughness: 0.22)
    static let slate = DeviceFinish.satin(0.36, 0.38, 0.395)

    static func parts() -> [DevicePart] {
        [
            DevicePart(Ting.shell() + Ting.hinge(), body),
            DevicePart(plate(), grey),
            DevicePart(foam() + Ting.gaps() + pinhole(), .matte(0.06, 0.06, 0.06)),
            DevicePart(Ting.cover(), white),
            DevicePart(Ting.button(down: 14), orange),
            DevicePart(Ting.handle(), orange, isPressed: true),
            DevicePart(Ting.button(down: 34), .satin(0.86, 0.85, 0.83)),
            DevicePart(Ting.button(down: 68), .satin(0.62, 0.615, 0.62)),
            DevicePart(Ting.sleeve(), .satin(0.54, 0.54, 0.55)),
            DevicePart(Ting.cable(), .satin(0.8, 0.8, 0.8)),
            DevicePart(Ting.clip(), slate),
            DevicePart(Ting.emblems(), DeviceFinish(red: 0.32, green: 0.34, blue: 0.35, roughness: 0.24)),
            DevicePart(trays(), .satin(0.66, 0.665, 0.67)),
            DevicePart(lights(down: [12.05, 16, 20, 31.9, 35.9, 39.8]), .gloss(0.36, 0.365, 0.375)),
            DevicePart(lights(down: [8.05]), .lamp(1, 0.27, 0.06)),
            DevicePart(lights(down: [28]), .lamp(1, 0.97, 0.94)),
            DevicePart(mic(), .matte(0.09, 0.09, 0.09)),
            DevicePart(fx(), .matte(0.97, 0.33, 0.1)),
        ]
    }

    // MARK: Front

    private static let columns = 14
    private static let rows = 12
    private static let pitch = SIMD2(3.98, 3.95)
    private static let radius = 1.42
    /// The columns that make room for the two rows of lights.
    private static let lightColumns = 11...12
    /// The lights' windows, by how far down their middles are.
    private static let windows = [14.0, 33.9]
    private static let windowSize = SIMD2(4.0, 16.0)
    private static let windowDepth = 0.7
    private static let edge = 0.3

    /// The edges of the plate between its columns, left to right.
    private static func across(_ line: Int) -> Double {
        let end = Ting.width / 2 - edge
        return line == 0 ? -end : line == columns ? end : (Double(line) - Double(columns) / 2) * pitch.x
    }

    /// The edges between its rows, top to bottom.
    private static func down(_ line: Int) -> Double {
        let distance = line == 0 ? edge : line == rows ? Ting.grilleHeight - edge : 0.24 + Double(line) * pitch.y
        return Ting.down(distance)
    }

    /// One flat plate: a ring of shallow dimples around a hundred open holes.
    private static func plate() -> DeviceMesh {
        var dimples: [DeviceHole] = []
        var holes: [DeviceHole] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let isRim = row == 0 || row == rows - 1 || column == 0 || column == columns - 1
                if !isRim, lightColumns.contains(column) { continue }
                let hole = DeviceHole(
                    centre: SIMD2(
                        (Double(column) - Double(columns - 1) / 2) * pitch.x, Ting.down(2.2 + Double(row) * pitch.y)),
                    radius: radius,
                    patch: [
                        SIMD2(across(column), down(row + 1)), SIMD2(across(column + 1), down(row + 1)),
                        SIMD2(across(column + 1), down(row)), SIMD2(across(column), down(row)),
                    ])
                if isRim { dimples.append(hole) } else { holes.append(hole) }
            }
        }
        var plate = DeviceMesh.slab(
            .rectangle(width: Ting.width, height: Ting.grilleHeight, radius: 0.3), depth: Ting.face - Ting.seam,
            edge: edge, isOpen: true
        ).moved(0, Ting.down(Ting.grilleHeight / 2), (Ting.face + Ting.seam) / 2)
        plate += DeviceMesh.perforated(dimples, sides: 20, depth: 0.35).moved(0, 0, Ting.face)
        plate += DeviceMesh.perforated(holes, sides: 20, depth: 2).moved(0, 0, Ting.face)
        let middle = down(rows / 2)
        plate += window(windows[0], from: middle, to: down(1))
        plate += window(windows[1], from: down(rows - 1), to: middle)
        return plate
    }

    /// The black foam, which shows through the open holes.
    private static func foam() -> DeviceMesh {
        let (left, right) = (across(1), across(lightColumns.lowerBound))
        let (top, bottom) = (down(1), down(rows - 1))
        return DeviceMesh.slab(.rectangle(width: right - left, height: top - bottom), depth: 0.1)
            .moved((left + right) / 2, (top + bottom) / 2, Ting.face - 1.4)
    }

    private static let windowMiddle = across(lightColumns.lowerBound + 1)

    /// The flat part of the plate around one window, and the window's sides.
    private static func window(_ place: Double, from bottom: Double, to top: Double) -> DeviceMesh {
        let centre = Ting.down(place)
        let round = windowSize.x / 2
        let straight = windowSize.y / 2 - round
        // Up from the bottom of the window to its top: how high, and how far
        // its side is from the middle there.
        let side = (0...24).map { step -> SIMD2<Double> in
            let angle = Double(step) / 24 * .pi - .pi / 2
            return SIMD2(round * cos(angle), centre + (step < 12 ? -straight : straight) + round * sin(angle))
        }
        let heights = [SIMD2(0, bottom)] + side + [SIMD2(0, top)]
        let (left, right) = (across(lightColumns.lowerBound), across(lightColumns.upperBound + 1))
        var mesh = DeviceMesh()
        for (low, high) in zip(heights, heights.dropFirst()) where high.y - low.y > 1e-6 {
            for (end, isLeft) in [(left, true), (right, false)] {
                mesh += DeviceMesh.surface(2, by: 1, facingAway: isLeft) { u, v in
                    let at = low + (high - low) * v
                    let from = windowMiddle + (isLeft ? -at.x : at.x)
                    return SIMD3(from + (end - from) * u, at.y, Ting.face)
                }
            }
        }
        for isLeft in [true, false] {
            mesh += DeviceMesh.surface(1, by: 48, facingAway: !isLeft) { u, v in
                let position = v * Double(side.count - 1)
                let index = min(Int(position), side.count - 2)
                let at = side[index] + (side[index + 1] - side[index]) * (position - Double(index))
                return SIMD3(windowMiddle + (isLeft ? -at.x : at.x), at.y, Ting.face - windowDepth * u)
            }
        }
        return mesh
    }

    private static func trays() -> DeviceMesh {
        windows.reduce(into: DeviceMesh()) { trays, place in
            trays += DeviceMesh.slab(
                .rectangle(width: windowSize.x, height: windowSize.y, radius: windowSize.x / 2 - 0.001), depth: 0.2
            ).moved(windowMiddle, Ting.down(place), Ting.face - windowDepth)
        }
    }

    private static func lights(down places: [Double]) -> DeviceMesh {
        Ting.lights(down: places, across: windowMiddle, radius: 1.3, height: Ting.face - windowDepth + 0.1)
    }

    // MARK: Back

    private static func pinhole() -> DeviceMesh {
        DeviceMesh.slab(.circle(radius: 0.45, steps: 20), depth: 0.06).moved(0, Ting.down(6.7), -Ting.face)
    }

    // MARK: Lettering

    /// Drawn in millimetres from the body's top left corner, y running down.
    private static func mic() -> DeviceMesh {
        let m = CGMutablePath()
        let corners = [
            (0, 6.7), (0, 0), (0.98, 0), (2.75, 3.4), (4.52, 0), (5.5, 0), (5.5, 6.7), (4.76, 6.7), (4.76, 1.15),
            (3.06, 4.3), (2.44, 4.3), (0.74, 1.15), (0.74, 6.7),
        ]
        m.addLines(between: corners.map { CGPoint(x: 8.1 + $0.0, y: 56.2 + $0.1) })
        m.closeSubpath()

        let i = CGPath(rect: CGRect(x: 14.5, y: 56.2, width: 0.74, height: 6.7), transform: nil)

        let c = CGMutablePath()
        let box = CGRect(x: 16.37, y: 56.57, width: 4.51, height: 5.96)
        c.move(to: CGPoint(x: box.maxX, y: 60.65))
        let bends = [
            (CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)),
            (CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.minX, y: box.minY)),
            (CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY)),
            (CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: 58.45)),
        ]
        for (corner, next) in bends { c.addArc(tangent1End: corner, tangent2End: next, radius: 1.85) }
        c.addLine(to: CGPoint(x: box.maxX, y: 58.45))
        let stroke = c.copy(strokingWithWidth: 0.74, lineCap: .butt, lineJoin: .round, miterLimit: 1).normalized()

        return [m, i, stroke].reduce(into: DeviceMesh()) { letters, letter in letters += printed(letter) }
    }

    private static func fx() -> DeviceMesh {
        let strokes = [
            [(23.13, 56.23), (23.13, 58.97)], [(23.13, 56.23), (24.95, 56.23)], [(23.13, 57.65), (24.8, 57.65)],
            [(25.3, 56.23), (27.47, 58.97)], [(27.47, 56.23), (25.3, 58.97)],
        ]
        return strokes.reduce(into: DeviceMesh()) { letters, stroke in
            let line = CGMutablePath()
            line.addLines(between: stroke.map { CGPoint(x: $0.0, y: $0.1) })
            letters += printed(line.copy(strokingWithWidth: 0.27, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
    }

    private static func printed(_ shape: CGPath) -> DeviceMesh {
        Ting.printed(shape, from: CGPoint(x: -Ting.width / 2, y: Ting.height / 2))
    }
}
