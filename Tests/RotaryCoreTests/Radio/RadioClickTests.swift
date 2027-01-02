import Foundation
import Testing

@testable import RotaryCore

@Suite("The radio's click")
struct RadioClickTests {
    @Test("The squeeze is over before a shortcut is pressed, and neither has hard edges", arguments: RadioSound.allCases)
    func shape(_ sound: RadioSound) throws {
        for click in RadioClick.allCases {
            let samples = sound.samples(click, sampleRate: 48000)
            #expect(abs(Double(samples.count) / 48000 - click.length) < 0.001)
            let loudest = try #require(samples.map(abs).max())
            #expect(loudest <= RadioSound.peak + 0.01 && loudest > 0.1)
            #expect(abs(samples[0]) < 0.001 && abs(samples[samples.count - 1]) < 0.001)
            #expect(samples == sound.samples(click, sampleRate: 48000), "always the same")
        }
        #expect(RadioClick.squeeze.length <= 0.06, "a shortcut waits for it")
    }

    @Test("It lasts as long at any rate", arguments: [44100, 48000, 96000])
    func rates(_ rate: Double) {
        for sound in RadioSound.allCases {
            for click in RadioClick.allCases {
                #expect(abs(Double(sound.samples(click, sampleRate: rate).count) / rate - click.length) < 0.001)
            }
        }
    }

    private func level(_ samples: some Collection<Float>) -> Float {
        10 * log10(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count) + 1e-12)
    }

    @Test("A clunk and then static, and a hiss that is cut off", arguments: RadioSound.allCases)
    func chhk(_ sound: RadioSound) {
        let squeeze = sound.samples(.squeeze, sampleRate: 48000)
        #expect(level(squeeze[..<240]) > level(squeeze[960..<2640]) + 5, "the clunk")
        #expect(level(squeeze[480..<576]) < level(squeeze[..<240]) - 12, "dry")
        let hiss = sound.samples(.letGo, sampleRate: 48000)
        #expect(level(hiss[5000..<5700]) > -36 && level(hiss.suffix(192)) < level(hiss[5000..<5700]) - 10, "the cut")
    }

    /// How alike a sound is to itself a moment later: near 1 for a tone or a buzz.
    @Test("It has no buzz, tone or beep", arguments: RadioSound.allCases)
    func noTone(_ sound: RadioSound) {
        let hiss = Array(sound.samples(.letGo, sampleRate: 48000)[480..<5760])
        let whole = hiss.reduce(0) { $0 + $1 * $1 }
        var most: Float = 0
        for lag in 144...960 {
            var sum: Float = 0
            for index in lag..<hiss.count { sum += hiss[index] * hiss[index - lag] }
            let share = Float(hiss.count - lag) / Float(hiss.count)
            most = max(most, sum / whole / share)
        }
        #expect(most < 0.45, "\(most)")
    }

    /// A recording with the click in it, from this step on.
    private func mix(_ levels: SoundLevels, into real: RealHandle, at start: Int) -> RealHandle {
        func add(_ one: [Float], _ other: [Float]) -> [Float] {
            one.enumerated().map { index, level in
                guard other.indices.contains(index - start) else { return level }
                return 10 * log10(pow(10, level / 10) + pow(10, other[index - start] / 10))
            }
        }
        return RealHandle(steps: add(real.steps, levels.steps), hiss: add(real.hiss, levels.hiss))
    }

    private func moves(_ real: RealHandle) -> [Bool] {
        var handle = HandleFollower()
        var moves: [Bool] = []
        for (step, hiss) in zip(real.steps, real.hiss) {
            let before = handle.isHeld
            handle.hear([step], restingAt: -84, hiss: ([hiss], -90), isKnown: true)
            if handle.isHeld != before { moves.append(handle.isHeld) }
        }
        return moves
    }

    @Test(
        "Picked up by the Ting, it is never taken for the handle",
        arguments: RadioSound.allCases, [1, 0.3, 0.1, 0.03, 0.01] as [Float])
    func neverAHandle(_ sound: RadioSound, gain: Float) {
        for click in RadioClick.allCases { neverAHandle(sound.samples(click, sampleRate: 48000), gain, "\(click)") }
    }

    private func neverAHandle(_ samples: [Float], _ gain: Float, _ name: String) {
        var levels = SoundLevels(sampleRate: 48000)
        levels.add(samples.map { $0 * gain } + [Float](repeating: 0, count: 2400))
        // The first is as loud as if it were fed in by wire, which no Ting hears.
        // In silence, then all through two real squeezes and a held handle.
        #expect(moves(mix(levels, into: RealHandle(silent: 200), at: 100)).isEmpty, "\(name)")
        for start in stride(from: 0, to: 1100, by: 23) {
            #expect(moves(mix(levels, into: .hellos, at: start)) == [true, false, true, false], "\(name) at \(start)")
        }
        for start in stride(from: 0, to: 480, by: 11) {
            #expect(moves(mix(levels, into: .heldAndBumped, at: start)) == [true], "\(name) at \(start)")
        }
    }

    @Test("It plays where the Mac's sound does, but never into the Ting or the phone")
    func output() {
        let mac = AudioDevice(uid: "BuiltInSpeakerDevice", name: "Mac Speakers", model: "", inputChannels: 0)
        let studio = AudioDevice(uid: "studio", name: "Studio", model: "")
        let ting = AudioDevice(uid: "usb", name: "USB Audio Device", model: "USB Audio Device:0D8C:0014")
        let phone = AudioDevice(uid: "phone", name: PopPhoneIdentifier.audioDeviceName, model: "", inputChannels: 0)
        let all = [mac, studio, ting, phone]
        #expect(RadioSpeaker.output("studio", among: all)?.uid == "studio")
        #expect(RadioSpeaker.output("usb", among: all)?.uid == mac.uid)
        #expect(RadioSpeaker.output("phone", among: all)?.uid == mac.uid)
        #expect(RadioSpeaker.output("usb", among: [ting]) == nil, "rather nothing")
    }
}

@Suite("Waking for the handle")
struct SoundAlarmTests {
    @Test("A jump wakes whoever waits, and steady sound doesn't")
    func jump() async {
        let alarm = SoundAlarm()
        let clock = ContinuousClock()
        alarm.hear([-90, -89, -91, -90])
        let quiet = await clock.measure { await alarm.wait(atMost: .milliseconds(60)) }
        #expect(quiet >= .milliseconds(55))
        async let woken = clock.measure { await alarm.wait(atMost: .seconds(20)) }
        try? await Task.sleep(for: .milliseconds(50))
        alarm.hear([-50])
        #expect(await woken < .seconds(10))
    }

    @Test("A jump while nobody waits isn't lost")
    func early() async {
        let alarm = SoundAlarm()
        alarm.hear([-90, -50])
        #expect(await ContinuousClock().measure { await alarm.wait(atMost: .seconds(20)) } < .seconds(10))
    }
}
