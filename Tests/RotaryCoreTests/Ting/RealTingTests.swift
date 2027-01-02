import Testing

@testable import RotaryCore

@Suite("What a real Ting sounded like")
struct RealTingTests {
    private func readings(_ prints: [[Double]]) -> [RestingCheck.Reading] {
        let prints = prints.map(SoundPrint.init(levels:))
        return zip(prints, prints.dropFirst()).map { RestingCheck.measured.reading(of: [$0, $1]) }
    }

    @Test("The measured check tells it from an empty adapter")
    func silence() {
        #expect(RestingCheck.measured.isReliable)
        #expect(readings(RealTing.empty).allSatisfy { $0 == .empty })
        #expect(readings(RealTing.emptiedAgain).allSatisfy { $0 == .empty })
        #expect(readings(RealTing.awake).allSatisfy { $0 == .pluggedIn })
        #expect(readings(RealTing.awakeAndHeld).allSatisfy { $0 == .pluggedIn })
        #expect(readings(RealTing.asleep).allSatisfy { $0 == .unsure })
    }

    @Test("It only fits the adapter it was measured on, set as it was")
    func fits() {
        var adapter = AudioDevice(
            uid: "usb-1", name: "USB Audio Device", model: "USB Audio Device:0D8C:0014", inputVolume: 0.3951)
        #expect(RestingCheck.measured.fits(adapter))
        adapter.inputVolume = 0.6
        #expect(!RestingCheck.measured.fits(adapter))
        adapter.inputVolume = 0.3951
        adapter.model = "USB Audio Device:0D8C:0012"
        #expect(!RestingCheck.measured.fits(adapter))
    }

    @Test("Hellos and effects are squeezes, even when the effect takes seconds to fade")
    func squeezes() {
        for levels in [RealTing.twoHellos, RealTing.effectWithATail, RealTing.effectWithALongTail] {
            #expect(!SqueezeCheck.squeezes(in: levels, restingAt: RestingCheck.measured.restingLevel).isEmpty)
        }
    }

    @Test("Plugging it in and pulling it out are not")
    func plugs() {
        for levels in RealTing.plugging + RealTing.pulling {
            #expect(SqueezeCheck.squeezes(in: levels, restingAt: RestingCheck.measured.restingLevel).isEmpty)
        }
    }
}
