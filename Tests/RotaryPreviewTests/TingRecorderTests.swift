import AVFoundation
import Foundation
import RotaryCore
import Testing

@testable import RotaryPreview

@Suite("Keeping what the adapter picks up")
struct TingRecorderTests {
    /// Sound on two channels, one ten times as loud as the other.
    private func tone(_ seconds: Double, at size: Float, rate: Double = 48000) -> [Float] {
        (0..<Int(seconds * rate)).flatMap { index in
            let sample = size * Float(sin(2 * .pi * 440 * Double(index) / rate))
            return [sample, sample / 10]
        }
    }

    @Test("Each step has its own levels, and marks where the listening began")
    func steps() throws {
        let recorder = TingRecorder()
        recorder.begin()
        recorder.add(tone(1, at: 0.5), 2, 48000)
        #expect(recorder.current.levels.count == 100)
        #expect(recorder.current.heard.isEmpty)

        recorder.begin()
        recorder.add(tone(1, at: 0.05), 2, 48000)
        recorder.listen(keepingSound: true)
        recorder.add(tone(2, at: 0.005), 2, 48000)
        let recording = recorder.current
        #expect(recording.levels.count == 300)
        #expect(recording.listenedFrom == 100)
        #expect(recording.heard.count == 200)
        #expect(recording.prints.count == 2)
        // A sine is 3 dB under its peak.
        #expect(abs(recording.levels[50] - -29.0) < 0.2)
        #expect(abs(recording.levels[250] - -49.0) < 0.2)
        #expect(abs(recording.otherLevels[250] - -69.0) < 0.2)
        #expect(recorder.currentClip.samples.count == 2 * 2 * 48000)
        #expect(recorder.currentClip.channels == 2)
    }

    @Test("Sound is only kept when asked to")
    func noSound() {
        let recorder = TingRecorder()
        recorder.add(tone(1, at: 0.5), 2, 48000)
        recorder.listen(keepingSound: false)
        recorder.add(tone(1, at: 0.5), 2, 48000)
        #expect(recorder.current.heard.count == 100)
        #expect(recorder.currentClip.samples.isEmpty)
    }

    @Test("An adapter that comes back at another rate is measured afresh")
    func newRate() {
        let recorder = TingRecorder()
        recorder.begin()
        recorder.listen(keepingSound: true)
        recorder.add(tone(1, at: 0.5), 2, 48000)
        recorder.add(tone(1, at: 0.5, rate: 44100), 2, 44100)
        #expect(recorder.current.levels.count == 100)
        #expect(recorder.current.heard.count == 100)
        #expect(recorder.currentClip.sampleRate == 44100)
        #expect(recorder.currentClip.samples.count == 2 * 44100)
    }

    @Test("A saved clip holds the sound as it was, both channels of it")
    func clip() throws {
        let url = URL.temporaryDirectory.appending(path: "clip-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let sound = tone(0.5, at: 0.001)
        try SoundClip.write(sound, channels: 2, sampleRate: 48000, to: url)
        let file = try AVAudioFile(forReading: url)
        #expect(file.fileFormat.channelCount == 2)
        #expect(file.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int == 24)
        #expect(file.length == 24000)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 24000))
        try file.read(into: buffer)
        let channels = try #require(buffer.floatChannelData)
        for frame in 0..<24000 {
            #expect(abs(channels[0][frame] - sound[2 * frame]) < 3e-7)
            #expect(abs(channels[1][frame] - sound[2 * frame + 1]) < 3e-7)
        }
        #expect(throws: SoundClip.Problem.self) {
            try SoundClip.write([], channels: 1, sampleRate: 48000, to: url)
        }
    }
}
