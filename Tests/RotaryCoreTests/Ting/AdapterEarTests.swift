import Foundation
import Synchronization
import Testing

@testable import RotaryCore

/// The real listening code, handed sound the way macOS hands it over. No
/// microphone is opened.
@Suite("Taking in sound from an adapter")
struct AdapterEarTests {
    private func deliver(_ samples: [Float], channels: Int, rate: Double = 48000, to ear: AdapterEar) {
        // It comes in small pieces.
        for start in stride(from: 0, to: samples.count, by: 512 * channels) {
            let piece = Array(samples[start..<min(start + 512 * channels, samples.count)])
            ear.take(piece, channels: channels, sampleRate: rate)
        }
    }

    @Test("One channel is heard as it is")
    func mono() {
        var sound = MadeUpSound()
        sound.rest(2)
        let ear = AdapterEar()
        deliver(sound.samples, channels: 1, to: ear)
        #expect(ear.heard.steps == sound.steps)
        #expect(ear.heard.quiet.count == 2)
        ear.forget()
        #expect(ear.heard.steps.isEmpty)
        #expect(ear.heard.total == 200)
    }

    @Test("Of two channels it listens to the first, and hands both over")
    func stereo() {
        var (left, right) = (MadeUpSound(seed: 1), MadeUpSound(seed: 2))
        left.rest(1, at: -80)
        right.rest(1, at: -40)
        let both = zip(left.samples, right.samples).flatMap { [$0, $1] }
        let handed = Mutex<(samples: [Float], channels: Int, rate: Double)>(([], 0, 0))
        let ear = AdapterEar { samples, channels, rate in
            handed.withLock { $0 = ($0.samples + samples, channels, rate) }
        }
        deliver(both, channels: 2, to: ear)
        #expect(ear.heard.steps == left.steps)
        #expect(handed.withLock { $0.samples } == both)
        #expect(handed.withLock { $0.channels } == 2)
        #expect(handed.withLock { $0.rate } == 48000)
    }

    @Test("Sound at another rate than the adapter claimed is measured right")
    func otherRate() {
        let ear = AdapterEar()
        deliver([Float](repeating: 0.001, count: 44100), channels: 1, rate: 44100, to: ear)
        #expect(ear.heard.total == 100)
    }

    @Test("A device that isn’t there is not opened")
    func missing() async {
        let ear = AdapterEar()
        #expect(await ear.start(AudioDevice(uid: "nothing-like-this", name: "Nothing", model: "Nothing")) == false)
        ear.stop()
    }
}
