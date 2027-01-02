import AppKit
import Testing

@testable import RotaryUI

@MainActor
@Suite("The waveform's bars")
struct LiveBarsTests {
    private func view(isOpen: @escaping () -> Bool = { true }) -> LiveBarsView {
        let view = LiveBarsView()
        view.isSeen = isOpen
        view.listens = { true }
        view.visibilityChanged()
        return view
    }

    @Test("Their clock runs only while a device is there and they can be seen")
    func clock() {
        var (isOpen, seen) = (true, [Bool]())
        let view = view { isOpen }
        #expect(view.clock == nil)
        view.follow(.popPhone)
        #expect(view.clock != nil)
        view.onVisible = { seen.append($0) }
        isOpen = false
        view.visibilityChanged()
        #expect(view.clock == nil && seen == [false], "a closed menu stops the clock and the metering")
        isOpen = true
        view.visibilityChanged()
        #expect(view.clock != nil && seen == [false, true])
        view.follow(nil)
        #expect(view.clock == nil && view.isVisible)
        view.follow(.ting)
        view.end()
        #expect(view.clock == nil && seen == [false, true, false])
    }

    @Test("They are drawn again only if they look different")
    func still() {
        let view = view()
        view.follow(.ting)
        #expect(!view.tick() && !view.tick(), "silence after silence")
        view.level = { 0.5 }
        #expect(view.tick())
        view.level = { 0 }
        for _ in 0..<150 { view.tick() }
        #expect(!view.tick(), "it fades to nothing, and then rests")
    }

    @Test("Another device starts with an empty row")
    func otherDevice() {
        let view = view()
        view.follow(.ting)
        view.level = { 1 }
        view.tick()
        #expect(view.samples == [1])
        view.follow(.popPhone)
        #expect(view.samples.isEmpty)
    }
}
