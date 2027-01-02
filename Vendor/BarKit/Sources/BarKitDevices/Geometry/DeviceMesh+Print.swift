import CoreGraphics
import CoreText
import simd

extension DeviceMesh {
    /// A flat shape standing slightly proud of the plane it lies in, facing z:
    /// printed or moulded markings. Overlapping lines and holes work, as in
    /// the letters of a font.
    /// - Parameter height: How far it stands up. A print needs only a hair,
    ///   enough to sit in front of the surface it is on.
    public static func raised(_ path: CGPath, height: Double = 0.05) -> DeviceMesh {
        let loops = flattened(path)
        var mesh = DeviceMesh()

        // Slice the shape into strips between neighbouring corners; inside a
        // strip every edge is straight, so each filled span is a trapezium.
        let levels = Set(loops.joined().map(\.y)).sorted()
        for (low, high) in zip(levels, levels.dropFirst()) where high - low > 1e-6 {
            let middle = (low + high) / 2
            var crossings: [(middle: Double, low: Double, high: Double)] = []
            for loop in loops {
                for (start, end) in zip(loop, loop.dropFirst() + loop.prefix(1))
                where (start.y > middle) != (end.y > middle) {
                    let x = { (y: Double) in start.x + (end.x - start.x) * (y - start.y) / (end.y - start.y) }
                    crossings.append((x(middle), x(low), x(high)))
                }
            }
            crossings.sort { $0.middle < $1.middle }
            for index in stride(from: 0, to: crossings.count - 1, by: 2) {
                let (left, right) = (crossings[index], crossings[index + 1])
                let up = SIMD3<Double>(0, 0, 1)
                mesh.addQuad(
                    mesh.add(SIMD3(left.low, low, height), normal: up),
                    mesh.add(SIMD3(right.low, low, height), normal: up),
                    mesh.add(SIMD3(right.high, high, height), normal: up),
                    mesh.add(SIMD3(left.high, high, height), normal: up))
            }
        }

        for loop in loops {
            for (start, end) in zip(loop, loop.dropFirst() + loop.prefix(1)) where simd_distance(start, end) > 1e-9 {
                let along = simd_normalize(end - start)
                let side = SIMD3(along.y, -along.x, 0)
                mesh.addQuad(
                    mesh.add(SIMD3(start.x, start.y, 0), normal: side),
                    mesh.add(SIMD3(end.x, end.y, 0), normal: side),
                    mesh.add(SIMD3(end.x, end.y, height), normal: side),
                    mesh.add(SIMD3(start.x, start.y, height), normal: side))
            }
        }
        return mesh
    }

    /// A line of text, its baseline starting at the origin.
    /// - Parameter capHeight: The height of its capitals.
    public static func text(
        _ text: String, font name: String = "HelveticaNeue-Medium", capHeight: Double, height: Double = 0.05
    ) -> DeviceMesh {
        let unit = CTFontCreateWithName(name as CFString, 100, nil)
        let font = CTFontCreateWithName(name as CFString, 100 * capHeight / CTFontGetCapHeight(unit), nil)
        let characters = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count)
        var advances = [CGSize](repeating: .zero, count: glyphs.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, glyphs, &advances, glyphs.count)
        let line = CGMutablePath()
        var x: CGFloat = 0
        for (glyph, advance) in zip(glyphs, advances) {
            if let outline = CTFontCreatePathForGlyph(font, glyph, nil) {
                line.addPath(outline, transform: CGAffineTransform(translationX: x, y: 0))
            }
            x += advance.width
        }
        return raised(line, height: height)
    }

    /// The path's outlines as closed loops of straight lines.
    private static func flattened(_ path: CGPath) -> [[SIMD2<Double>]] {
        var loops: [[SIMD2<Double>]] = []
        let point = { (point: CGPoint) in SIMD2(Double(point.x), Double(point.y)) }
        path.applyWithBlock { element in
            let points = element.pointee.points
            let current = loops.last?.last ?? .zero
            switch element.pointee.type {
            case .moveToPoint:
                loops.append([point(points[0])])
            case .addLineToPoint:
                loops[loops.count - 1].append(point(points[0]))
            case .addQuadCurveToPoint:
                let (control, end) = (point(points[0]), point(points[1]))
                for step in 1...6 {
                    let t = Double(step) / 6
                    let first = simd_mix(current, control, SIMD2(repeating: t))
                    let second = simd_mix(control, end, SIMD2(repeating: t))
                    loops[loops.count - 1].append(simd_mix(first, second, SIMD2(repeating: t)))
                }
            case .addCurveToPoint:
                let (one, two, end) = (point(points[0]), point(points[1]), point(points[2]))
                for step in 1...8 {
                    let t = Double(step) / 8
                    let s = 1 - t
                    let start = current * (s * s * s) + one * (3 * s * s * t)
                    loops[loops.count - 1].append(start + two * (3 * s * t * t) + end * (t * t * t))
                }
            case .closeSubpath:
                break
            @unknown default:
                break
            }
        }
        return loops.compactMap { loop in
            var loop = loop
            if let first = loop.first, let last = loop.last, loop.count > 1, simd_distance(first, last) < 1e-9 {
                loop.removeLast()
            }
            return loop.count > 2 ? loop : nil
        }
    }
}
