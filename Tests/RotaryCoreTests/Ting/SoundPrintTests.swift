import Foundation
import Testing

@testable import RotaryCore

@Suite("Prints of silence")
struct SoundPrintTests {
    private func tone(_ pitch: Double, at level: Double, rate: Double = 48000) -> [Float] {
        let size = pow(10, level / 20) * 2.0.squareRoot()
        return (0..<Int(rate)).map { Float(size * sin(2 * .pi * pitch * Double($0) / rate)) }
    }

    @Test("A tone shows up at its own level, in its own band", arguments: [44100.0, 48000, 96000])
    func band(rate: Double) throws {
        var printer = SoundPrinter(sampleRate: rate)
        let prints = printer.add(tone(1130, at: -40, rate: rate))
        let print = try #require(prints.first)
        let band = try #require(SoundPrint.bands.lastIndex { $0 <= 1130 })
        #expect(abs(print.levels[band] + 40) < 0.5)
        for (index, level) in print.levels.enumerated() where index != band { #expect(level < -80) }
    }

    @Test("Mains hum and its overtones stay out of the bands")
    func hum() throws {
        let sound = zip(tone(50, at: -50), tone(250, at: -60)).map { $0 + $1 }
        var printer = SoundPrinter(sampleRate: 48000)
        let prints = printer.add(sound)
        let print = try #require(prints.first)
        #expect(abs(print.levels[SoundPrint.bands.count - 1] + 50) < 0.5)
        for level in print.levels.prefix(SoundPrint.bands.count - 1) { #expect(level < -80) }
    }

    @Test("Seconds are cut where they fall, however the sound arrives")
    func pieces() {
        let sound = tone(1130, at: -40) + tone(300, at: -50) + tone(1130, at: -40).prefix(100)
        var whole = SoundPrinter(sampleRate: 48000)
        var inPieces = SoundPrinter(sampleRate: 48000)
        var pieces: [SoundPrint] = []
        for start in stride(from: 0, to: sound.count, by: 512) {
            pieces += inPieces.add(sound[start..<min(start + 512, sound.count)])
        }
        let together = whole.add(sound)
        #expect(together == pieces)
        #expect(pieces.count == 2)
    }

    @Test("Only seconds in which nothing happened are kept")
    func quietSeconds() {
        var sound = MadeUpSound()
        sound.rest(2)
        sound.talk(words: 1, wordLength: 1)
        sound.rest(3)
        #expect(sound.heard.quiet.count == 5)
        #expect(sound.heard.total == 600)
    }
}
