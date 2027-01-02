import Foundation

/// Tells an adapter with the Ting in it from the same adapter with nothing in
/// it, by the sound of its silence.
///
/// It has to be taught, from recordings of that adapter both ways, and it says
/// whether the two were different enough to rely on. Something else plugged
/// into the same adapter may sound like the Ting.
public struct RestingCheck: Codable, Equatable, Sendable {
    public enum Reading: String, Codable, Sendable {
        case empty, pluggedIn, unsure
    }

    /// The adapter it was taught with, and that adapter's input volume then.
    public let model: String
    public let inputVolume: Float?
    /// The level the line rests at with the Ting in, in dBFS.
    public let restingLevel: Float
    /// How far apart empty and plugged in were, in standard deviations.
    public let separation: Double

    private let weights: [Double]
    private let empty: Side
    private let pluggedIn: Side
    /// How far each level may be from a side and still belong to it.
    private let reach: [Double]

    private struct Side: Codable, Equatable {
        var middle: [Double]
        var score: Double
    }

    /// Plug-ins needed each way. The adapter sounds slightly different each
    /// time, and that has to be known to be ignored.
    public static let takesNeeded = 3
    static let separationNeeded = 6.0

    /// Closer together than this, a reading would be a guess.
    public var isReliable: Bool { separation >= Self.separationNeeded }

    /// - Parameters:
    ///   - empty: One list of prints for each time the adapter was emptied.
    ///   - pluggedIn: One for each time the Ting was plugged in and left alone.
    /// - Returns: `nil` without enough recordings of both.
    public init?(
        empty: [[SoundPrint]], pluggedIn: [[SoundPrint]], restingLevel: Float, model: String, inputVolume: Float?
    ) {
        let sides = [empty, pluggedIn].map { takes in takes.map { $0.map(\.levels) }.filter { !$0.isEmpty } }
        guard sides.allSatisfy({ $0.count >= Self.takesNeeded }), let size = sides[0].first?.first?.count,
            sides.joined().joined().allSatisfy({ $0.count == size })
        else { return nil }
        let middles = sides.map { Self.mean(Array($0.joined())) }

        // How the levels wander together when nothing has changed, leaning
        // towards each wandering alone because there are few recordings.
        let wander = zip(sides, middles).flatMap { side, middle in
            side.joined().map { levels in zip(levels, middle).map { $0 - $1 } }
        }
        let spread = (0..<size).map { row in
            (0..<size).map { column in
                let shared = wander.reduce(0) { $0 + $1[row] * $1[column] } / Double(max(wander.count - 1, 1))
                return row == column ? shared + 0.25 : 0.7 * shared
            }
        }
        weights = Self.solve(spread, zip(middles[1], middles[0]).map { $0 - $1 })

        let scores = sides.map { [weights] side in side.map { take in take.map { Self.score($0, weights) } } }
        let averages = scores.map { Self.mean(Array($0.joined())) }
        let doubt = scores.flatMap { side in
            [Self.deviation(Array(side.joined())), Self.deviation(side.map(Self.mean))]
        }.max()
        separation = (averages[1] - averages[0]) / max(doubt ?? 0, 1e-9)
        self.empty = Side(middle: middles[0], score: averages[0])
        self.pluggedIn = Side(middle: middles[1], score: averages[1])
        reach = (0..<size).map { 4 * spread[$0][$0].squareRoot() }
        self.restingLevel = restingLevel
        self.model = model
        self.inputVolume = inputVolume
    }

    /// One that was taught before and is written down.
    init(
        model: String, inputVolume: Float?, restingLevel: Float, separation: Double, weights: [Double],
        empty: [Double], pluggedIn: [Double], reach: [Double]
    ) {
        self.model = model
        self.inputVolume = inputVolume
        self.restingLevel = restingLevel
        self.separation = separation
        self.weights = weights
        self.empty = Side(middle: empty, score: Self.score(empty, weights))
        self.pluggedIn = Side(middle: pluggedIn, score: Self.score(pluggedIn, weights))
        self.reach = reach
    }

    /// Whether it was taught with this adapter as it is now.
    public func fits(_ adapter: AudioDevice) -> Bool {
        guard adapter.model == model else { return false }
        guard let inputVolume, let now = adapter.inputVolume else { return true }
        return abs(inputVolume - now) < 0.01
    }

    /// - Parameter prints: Two seconds or more in which nothing happened.
    public func reading(of prints: [SoundPrint]) -> Reading {
        guard isReliable, prints.count >= 2, prints.allSatisfy({ $0.levels.count == weights.count }) else {
            return .unsure
        }
        let levels = weights.indices.map { index in Self.median(prints.map { $0.levels[index] }) }
        let strange = [empty, pluggedIn].map { side in
            weights.indices.count { abs(levels[$0] - side.middle[$0]) > reach[$0] }
        }
        guard Double(min(strange[0], strange[1])) <= 0.3 * Double(weights.count) else { return .unsure }
        let place = (Self.score(levels, weights) - empty.score) / (pluggedIn.score - empty.score)
        return place > 0.7 ? .pluggedIn : place < 0.3 ? .empty : .unsure
    }

    // MARK: Sums

    private static func score(_ levels: [Double], _ weights: [Double]) -> Double {
        zip(levels, weights).reduce(0) { $0 + $1.0 * $1.1 }
    }

    private static func mean(_ values: [Double]) -> Double {
        values.reduce(0, +) / Double(max(values.count, 1))
    }

    private static func mean(_ rows: [[Double]]) -> [Double] {
        guard let first = rows.first else { return [] }
        return first.indices.map { column in mean(rows.map { $0[column] }) }
    }

    private static func deviation(_ values: [Double]) -> Double {
        let middle = mean(values)
        return mean(values.map { ($0 - middle) * ($0 - middle) }).squareRoot()
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// Solves `matrix · x = goal` by elimination.
    private static func solve(_ matrix: [[Double]], _ goal: [Double]) -> [Double] {
        var rows = zip(matrix, goal).map { $0 + [$1] }
        let size = goal.count
        for column in 0..<size {
            let best = (column..<size).max { abs(rows[$0][column]) < abs(rows[$1][column]) } ?? column
            rows.swapAt(column, best)
            for row in 0..<size where row != column {
                let share = rows[row][column] / rows[column][column]
                for index in column...size { rows[row][index] -= share * rows[column][index] }
            }
        }
        return (0..<size).map { rows[$0][size] / rows[$0][$0] }
    }
}
