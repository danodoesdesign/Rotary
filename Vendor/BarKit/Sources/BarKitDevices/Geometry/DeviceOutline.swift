import simd

/// A line in a plane, sampled finely enough to look smooth, with the direction
/// that faces outwards at every sample. `DeviceMesh` revolves and extrudes it.
public struct DeviceOutline: Sendable {
    public struct Sample: Sendable {
        public var point: SIMD2<Double>
        /// Unit length, facing away from the material.
        public var normal: SIMD2<Double>

        public init(point: SIMD2<Double>, normal: SIMD2<Double>) {
            self.point = point
            self.normal = normal
        }
    }

    /// A corner of a straight-sided outline and how much it is rounded.
    public struct Corner: Sendable {
        public var point: SIMD2<Double>
        public var radius: Double

        public init(_ x: Double, _ y: Double, radius: Double = 0) {
            point = SIMD2(x, y)
            self.radius = radius
        }
    }

    public var samples: [Sample]

    public init(samples: [Sample]) {
        self.samples = samples
    }

    /// Straight lines between `corners`, each corner rounded by its radius.
    /// Walk an open outline with the outside on your left; walk a closed one
    /// anticlockwise.
    public init(corners: [Corner], closed: Bool = false) {
        samples = []
        let count = corners.count
        guard count > 1 else { return }
        for index in 0..<count {
            let corner = corners[index]
            guard closed || (index > 0 && index < count - 1) else {
                let other = index == 0 ? corners[1].point - corner.point : corner.point - corners[index - 1].point
                samples.append(Sample(point: corner.point, normal: Self.left(of: simd_normalize(other))))
                continue
            }
            let before = corners[(index + count - 1) % count].point
            let after = corners[(index + 1) % count].point
            samples += Self.rounded(corner, from: before, to: after, closed: closed)
        }
        if closed, let first = samples.first { samples.append(first) }
    }

    /// A curve given as a function over 0…1, walked with the outside on the left.
    public init(steps: Int, curve: (Double) -> SIMD2<Double>) {
        let step = 1 / Double(max(steps, 1))
        samples = (0...max(steps, 1)).map { index in
            let t = Double(index) * step
            let ahead = curve(min(t + step * 0.01, 1))
            let behind = curve(max(t - step * 0.01, 0))
            return Sample(point: curve(t), normal: Self.left(of: simd_normalize(ahead - behind)))
        }
    }

    public static func + (left: DeviceOutline, right: DeviceOutline) -> DeviceOutline {
        DeviceOutline(samples: left.samples + right.samples)
    }

    /// A closed rectangle centred on the origin.
    public static func rectangle(width: Double, height: Double, radius: Double = 0) -> DeviceOutline {
        let x = width / 2
        let y = height / 2
        return DeviceOutline(
            corners: [
                Corner(-x, -y, radius: radius), Corner(x, -y, radius: radius),
                Corner(x, y, radius: radius), Corner(-x, y, radius: radius),
            ],
            closed: true)
    }

    /// A closed circle centred on the origin.
    public static func circle(radius: Double, steps: Int = 40) -> DeviceOutline {
        DeviceOutline(
            samples: (0...steps).map { index in
                let angle = Double(index) / Double(steps) * 2 * .pi
                let direction = SIMD2(cos(angle), sin(angle))
                return Sample(point: direction * radius, normal: direction)
            })
    }

    /// The same line with no gap between samples longer than a share of its
    /// whole length. Shading is worked out at corners, so a long straight side
    /// needs some along the way.
    func divided(into parts: Int) -> DeviceOutline {
        let gaps = zip(samples, samples.dropFirst()).map { simd_distance($0.point, $1.point) }
        let longest = gaps.reduce(0, +) / Double(max(parts, 1))
        guard longest > 0, let first = samples.first else { return self }
        var divided = [first]
        for (index, gap) in gaps.enumerated() {
            let (from, to) = (samples[index], samples[index + 1])
            let steps = max(Int((gap / longest).rounded(.up)), 1)
            for step in 1...steps {
                let share = Double(step) / Double(steps)
                divided.append(
                    Sample(
                        point: simd_mix(from.point, to.point, SIMD2(repeating: share)),
                        normal: step == steps
                            ? to.normal : simd_normalize(simd_mix(from.normal, to.normal, SIMD2(repeating: share)))
                    ))
            }
        }
        return DeviceOutline(samples: divided)
    }

    private static func left(of direction: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2(-direction.y, direction.x)
    }

    private static func rounded(
        _ corner: Corner, from before: SIMD2<Double>, to after: SIMD2<Double>, closed: Bool
    ) -> [Sample] {
        let arriving = simd_normalize(corner.point - before)
        let leaving = simd_normalize(after - corner.point)
        // A closed outline runs anticlockwise, so its outside is on the right.
        let side: Double = closed ? -1 : 1
        let first = left(of: arriving) * side
        let last = left(of: leaving) * side
        let turn = atan2(simd_cross(arriving, leaving).z, simd_dot(arriving, leaving))
        guard corner.radius > 0, abs(turn) > 0.001 else {
            return [Sample(point: corner.point, normal: first), Sample(point: corner.point, normal: last)]
        }
        // The rounding may not eat more than half of either neighbouring line.
        let room = min(simd_distance(before, corner.point), simd_distance(after, corner.point)) / 2
        let reach = min(corner.radius * tan(abs(turn) / 2), room)
        let radius = reach / tan(abs(turn) / 2)
        let start = corner.point - arriving * reach
        let centre = start + left(of: arriving) * (turn > 0 ? radius : -radius)
        let steps = max(3, Int((abs(turn) / 0.2).rounded(.up)))
        return (0...steps).map { index in
            let angle = turn * Double(index) / Double(steps)
            let spin = simd_double2x2(columns: (SIMD2(cos(angle), sin(angle)), SIMD2(-sin(angle), cos(angle))))
            return Sample(point: centre + spin * (start - centre), normal: spin * first)
        }
    }
}
