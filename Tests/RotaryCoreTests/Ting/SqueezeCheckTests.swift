import Testing

@testable import RotaryCore

@Suite("Hearing a squeeze, on made-up sound")
struct SqueezeCheckTests {
    @Test("Squeezing, saying hello and letting go counts once")
    func hello() {
        for seed in 1...8 as ClosedRange<UInt64> {
            var sound = MadeUpSound(seed: seed)
            sound.rest(1.5)
            sound.talk(words: 2)
            sound.rest(1.5)
            #expect(SqueezeCheck.squeezes(in: sound.steps).count == 1)
        }
    }

    @Test("Pauses while the handle is held do not end the squeeze")
    func pauses() {
        // What went wrong in July: a gap in speech looked like letting go.
        var sound = MadeUpSound()
        sound.rest(1.5)
        sound.talk(words: 4, pause: 1.2)
        sound.rest(1.5)
        #expect(SqueezeCheck.squeezes(in: sound.steps).count == 1)
    }

    @Test("It is not a squeeze until the line has gone flat again")
    func stillHeld() {
        var sound = MadeUpSound()
        sound.rest(1.5)
        sound.talk(words: 3)
        sound.rest(1, at: -58)
        #expect(SqueezeCheck.squeezes(in: sound.steps).isEmpty)
    }

    @Test("Silence and plug clicks are not squeezes")
    func notSqueezes() {
        for seed in 1...8 as ClosedRange<UInt64> {
            var sound = MadeUpSound(seed: seed)
            sound.rest(2)
            #expect(SqueezeCheck.squeezes(in: sound.steps).isEmpty)
            sound.click()
            sound.rest(0.1)
            sound.click()
            sound.rest(2)
            #expect(SqueezeCheck.squeezes(in: sound.steps).isEmpty)
        }
    }

    @Test("Talking into a microphone that never switches off is not a squeeze")
    func ordinaryMicrophone() {
        var sound = MadeUpSound()
        for _ in 0..<4 {
            // A room is never level for long.
            sound.rest(0.3, at: -58)
            sound.rest(0.3, at: -49)
            sound.rest(0.2, at: -54)
        }
        sound.talk(words: 3, room: -52)
        for _ in 0..<4 {
            sound.rest(0.3, at: -48)
            sound.rest(0.3, at: -57)
        }
        #expect(SqueezeCheck.squeezes(in: sound.steps).isEmpty)
    }

    @Test("Once the adapter is known, a line that rests somewhere else is not the Ting")
    func learnedLevel() {
        var sound = MadeUpSound()
        sound.rest(1.5, at: -70)
        sound.talk(words: 2)
        sound.rest(1.5, at: -70)
        #expect(SqueezeCheck.squeezes(in: sound.steps).count == 1)
        #expect(SqueezeCheck.squeezes(in: sound.steps, restingAt: -84).isEmpty)
        #expect(SqueezeCheck.squeezes(in: sound.steps, restingAt: -69).count == 1)
    }

    @Test("An adapter that sits off centre still reads as quiet")
    func offCentre() throws {
        var sound = MadeUpSound()
        sound.rest(3)
        var levels = SoundLevels(sampleRate: MadeUpSound.sampleRate)
        levels.add(sound.samples.map { $0 + 0.01 })
        let resting = try #require(SoundLevels.restingLevel(of: levels.steps))
        #expect(abs(resting + 84) < 1.5)
    }
}
