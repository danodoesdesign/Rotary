import Foundation
import RotaryCore

/// Keeps what the adapter picks up during a step of the guided test.
final class TingRecorder: @unchecked Sendable {
    struct Recording: Sendable {
        /// The level every ten milliseconds since the step was first shown.
        var levels: [Float] = []
        /// The same for a second channel, if the adapter has one.
        var otherLevels: [Float] = []
        /// Where in `levels` the listening began.
        var listenedFrom = 0
        /// Prints of the quiet seconds since then.
        var prints: [SoundPrint] = []

        /// The levels since the listening began.
        var heard: [Float] { levels.suffix(max(levels.count - listenedFrom, 0)) }
    }

    /// The sound itself, its channels taking turns.
    struct Clip: Sendable {
        var samples: [Float] = []
        var channels = 1
        var sampleRate = 0.0
    }

    private let lock = NSLock()
    /// Up to two channels, measured without a break for as long as it runs.
    private var levels: [SoundLevels] = []
    private var stepStart = 0
    private var listenStart: Int?
    private var sound: HeardSound?
    private var clip = Clip()
    private var keepsClip = false

    /// A new step: what was kept of the last one goes.
    func begin() {
        lock.withLock {
            stepStart = levels.first?.steps.count ?? 0
            listenStart = nil
            sound = nil
            clip.samples = []
        }
    }

    /// The step has been done, so from here on it counts.
    func listen(keepingSound: Bool) {
        lock.withLock {
            listenStart = levels.first?.steps.count ?? 0
            keepsClip = keepingSound
        }
    }

    func add(_ samples: [Float], _ channels: Int, _ sampleRate: Double) {
        lock.withLock {
            if channels != clip.channels || sampleRate != clip.sampleRate || levels.isEmpty {
                // The first sound, or another adapter: start measuring afresh.
                clip = Clip(channels: channels, sampleRate: sampleRate)
                levels = (0..<min(channels, 2)).map { _ in SoundLevels(sampleRate: sampleRate) }
                sound = nil
                stepStart = 0
                if listenStart != nil { listenStart = 0 }
            }
            for channel in levels.indices {
                levels[channel].add(stride(from: channel, to: samples.count, by: channels).lazy.map { samples[$0] })
            }
            guard listenStart != nil else { return }
            if sound == nil { sound = HeardSound(sampleRate: sampleRate) }
            sound?.add(channels == 1 ? samples : stride(from: 0, to: samples.count, by: channels).map { samples[$0] })
            if keepsClip { clip.samples += samples }
        }
    }

    var current: Recording {
        lock.withLock {
            Recording(
                levels: levels.first.map { Array($0.steps.dropFirst(stepStart)) } ?? [],
                otherLevels: levels.count > 1 ? Array(levels[1].steps.dropFirst(stepStart)) : [],
                listenedFrom: (listenStart ?? levels.first?.steps.count ?? 0) - stepStart,
                prints: sound?.quiet ?? [])
        }
    }

    /// The sound since the listening began, if it was to be kept.
    var currentClip: Clip { lock.withLock { clip } }
}
