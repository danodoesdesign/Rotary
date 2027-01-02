import AppKit
import RotaryCore
import Testing

@testable import RotaryUI

@MainActor
@Suite("The radio click")
struct RadioTests {
    private let ting = FakeTing()
    private let radio = FakeRadio()
    private let keys = FakeKeys()

    private func start() async -> (RotaryModel, UserDefaults) {
        let made = makeModel(device: .ting, ting: ting, keys: keys, radio: radio)
        await made.model.start()
        return made
    }

    @Test("It is off until it is turned on, and stays on")
    func setting() async {
        let (model, defaults) = await start()
        ting.state = .connected
        ting.isSqueezed = true
        ting.isSqueezed = false
        #expect(!model.tingRadioClick && radio.played.isEmpty && !radio.isReady && !model.isCueShown)
        model.setTingRadioClick(true)
        #expect(radio.played == [.squeeze], "to hear what it is")
        #expect(reopen(defaults).tingRadioClick)
        model.stop()
    }

    @Test("The chosen radio is the one that is heard, and stays chosen")
    func choosing() async {
        let (model, defaults) = await start()
        #expect(model.tingRadioSound == .handheld)
        model.setTingRadioClick(true)
        model.hear(.letGo, as: .crackly)
        #expect(radio.played.last == .letGo && radio.sounds.last == .crackly)
        #expect(model.tingRadioSound == .handheld && !model.isCueShown, "hearing one doesn't choose it")
        model.setTingRadioSound(.fieldRadio)
        ting.state = .connected
        ting.isSqueezed = true
        ting.isSqueezed = false
        #expect(radio.sounds.suffix(2) == [.fieldRadio, .fieldRadio] && radio.played.suffix(2) == [.squeeze, .letGo])
        #expect(reopen(defaults).tingRadioSound == .fieldRadio)
        model.stop()
    }

    @Test("It clicks and lights up together, for either Ting", arguments: TingColour.allCases)
    func together(_ colour: TingColour) async {
        let (model, _) = await start()
        model.setTingColour(colour)
        model.setTingRadioClick(true)
        ting.state = .connected
        ting.isSqueezed = true
        #expect(radio.played == [.squeeze, .squeeze] && model.isCueShown)
        for _ in 0..<3000 where model.isCueShown { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(!model.isCueShown, "only for a moment")
        ting.isSqueezed = false
        #expect(radio.played.last == .letGo && model.isCueShown)
        model.stop()
        #expect(!model.isCueShown)
    }

    @Test("The keys go down after the click, and are up before the other")
    func aroundTheRecording() async {
        let (model, _) = await start()
        model.setTingMode(.hold)
        model.setShortcut(KeyboardShortcutSpec(keyCode: 97, modifiers: [.control]), for: .tingHold)
        ting.state = .connected
        model.setTingRadioClick(true)
        var heldAtClick: [Bool] = []
        radio.onPlay = { [keys] _ in heldAtClick.append(keys.held != nil) }
        radio.isSounding = true
        ting.isSqueezed = true
        // Longer than a shortcut otherwise takes.
        try? await Task.sleep(for: .milliseconds(200))
        #expect(keys.held == nil, "it can still be heard")
        radio.isSounding = false
        for _ in 0..<3000 where keys.held == nil { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(keys.held != nil)
        ting.isSqueezed = false
        #expect(heldAtClick == [false, false])
        model.stop()
    }

    @Test("Let go while it still sounds, and no key goes down at all")
    func shortSqueeze() async {
        let (model, _) = await start()
        model.setShortcut(KeyboardShortcutSpec(keyCode: 97, modifiers: [.control]), for: .tingHold)
        ting.state = .connected
        model.setTingRadioClick(true)
        radio.isSounding = true
        ting.isSqueezed = true
        try? await Task.sleep(for: .milliseconds(150))
        ting.isSqueezed = false
        radio.isSounding = false
        try? await Task.sleep(for: .milliseconds(150))
        #expect(keys.held == nil && !keys.log.contains("press"))
        model.stop()
    }

    @Test("It stands ready only while a Ting is there to be squeezed")
    func ready() async {
        let (model, _) = await start()
        model.setTingRadioClick(true)
        #expect(!radio.isReady)
        ting.state = .connected
        #expect(radio.isReady)
        ting.state = .noAdapter
        #expect(!radio.isReady)
        ting.state = .connected
        model.setDevice(.popPhone)
        #expect(!radio.isReady)
        model.setDevice(.ting)
        ting.state = .connected
        #expect(radio.isReady)
        model.stop()
        #expect(!radio.isReady)
    }
}
