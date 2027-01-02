import Foundation
import RotaryCore

/// What happened during a squeeze test, and the sound of the Ting, written to
/// this Mac as it happens. It keeps nothing unless a test is running.
///
/// The sound is exactly what the detector was given: 32-bit floats, their
/// channels taking turns. `sound.jsonl` says when each piece of it arrived.
final class SqueezeTape: @unchecked Sendable {
    struct Event: Codable, Equatable, Sendable {
        /// Seconds since the test began.
        var t: Double
        /// The time of day, to compare with what other apps have written down.
        var at: String
        var kind: String
        var step: String?
        var value: String?
    }

    struct Piece: Codable, Sendable {
        var t: Double
        /// Where it starts in the file, in samples of one channel.
        var frame: Int
        var frames: Int
        var channels: Int
        var rate: Double
    }

    static let events = "events.jsonl"
    static let sound = "sound.f32"
    static let pieces = "sound.jsonl"

    private let queue = DispatchQueue(label: "org.example.review.RotaryPreview.tape", qos: .utility)
    private let lock = NSLock()
    private var start: UInt64?
    private var step: String?

    // Touched only on `queue`.
    private var files: [String: FileHandle] = [:]
    private var frame = 0

    private static var now: UInt64 { DispatchTime.now().uptimeNanoseconds }

    /// - Returns: Whether it can be written there.
    func begin(in folder: URL) throws {
        end()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try queue.sync {
            frame = 0
            for name in [Self.events, Self.sound, Self.pieces] {
                let file = folder.appending(path: name)
                try Data().write(to: file)
                files[name] = try FileHandle(forWritingTo: file)
            }
        }
        lock.withLock { (start, step) = (Self.now, nil) }
    }

    /// Returns once everything has been written.
    func end() {
        lock.withLock { start = nil }
        queue.sync {
            for file in files.values { try? file.close() }
            files = [:]
        }
    }

    func setStep(_ step: String?) { lock.withLock { self.step = step } }

    func note(_ kind: String, _ value: String? = nil) {
        guard let (t, step) = moment else { return }
        let date = Date.now
        queue.async { [self] in
            let at = date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true))
            write(Event(t: t, at: at, kind: kind, step: step, value: value), to: Self.events)
        }
    }

    func add(_ samples: [Float], _ channels: Int, _ rate: Double) {
        guard let (t, _) = moment else { return }
        queue.async { [self] in
            guard let file = files[Self.sound] else { return }
            try? file.write(contentsOf: samples.withUnsafeBytes { Data($0) })
            let frames = samples.count / max(channels, 1)
            write(Piece(t: t, frame: frame, frames: frames, channels: channels, rate: rate), to: Self.pieces)
            frame += frames
        }
    }

    private var moment: (Double, String?)? {
        lock.withLock { start.map { (Double(Self.now - $0) / 1e9, step) } }
    }

    private func write(_ line: some Encodable, to name: String) {
        guard let file = files[name], var data = try? JSONEncoder().encode(line) else { return }
        data.append(0x0A)
        try? file.write(contentsOf: data)
    }
}
