import Foundation
import RotaryCore
import Testing

@testable import RotaryUI

@MainActor
@Suite("Holding the POP Phone's button")
struct HoldTests {
    private let phone = FakePhone()
    private let button = FakeButton()
    private let hold = FakeHold()
    private let keys = FakeKeys()
    private let a = KeyboardShortcutSpec(keyCode: 0, modifiers: [.command])
    private let b = KeyboardShortcutSpec(keyCode: 11, modifiers: [.command])

    private func start(
        _ mode: PopPhoneShortcutMode, _ set: [ShortcutSlot: KeyboardShortcutSpec]
    ) async -> (RotaryModel, UserDefaults) {
        let (model, defaults) = makeModel(phone: phone, keys: keys, button: button, hold: hold)
        model.setPopPhoneMode(mode)
        for slot in ShortcutSlot.allCases { model.setShortcut(set[slot], for: slot) }
        await model.start()
        await plug(model, true)
        return (model, defaults)
    }

    private func plug(_ model: RotaryModel, _ isIn: Bool) async {
        phone.plug(isIn)
        for _ in 0..<2000 where model.isConnected != isIn { try? await Task.sleep(for: .milliseconds(1)) }
    }

    @Test("One is held for exactly as long as the button is")
    func held() async {
        let (model, _) = await start(.hold, [.popPhoneHold: a])
        #expect(hold.isListening)
        button.press()
        #expect(keys.held == a.chord && model.press.isHeld && model.isPressShown)
        hold.letGo()
        #expect(keys.held == nil && !model.press.isHeld)
        #expect(keys.log == ["press", "release"])
        model.stop()
    }

    @Test("One at the start, one at the end, and either can be empty")
    func ends() async {
        let (model, _) = await start(.press, [.popPhoneDown: a, .popPhoneUp: b])
        button.press()
        #expect(keys.taps == [a.chord])
        hold.letGo()
        #expect(keys.taps == [a.chord, b.chord])
        model.setShortcut(nil, for: .popPhoneDown)
        button.press()
        #expect(keys.taps.count == 2)
        hold.letGo()
        #expect(keys.taps == [a.chord, b.chord, b.chord])
        model.setShortcut(a, for: .popPhoneDown)
        model.setShortcut(nil, for: .popPhoneUp)
        button.press()
        hold.letGo()
        #expect(keys.taps.last == a.chord && keys.taps.count == 4)
        model.stop()
    }

    @Test("Nothing stays held when the phone goes, Rotary quits or the settings change")
    func letsGo() async {
        let (model, _) = await start(.hold, [.popPhoneHold: a])
        button.press()
        await plug(model, false)
        #expect(keys.held == nil && !model.press.isHeld && !hold.isListening)
        await plug(model, true)
        #expect(hold.isListening)
        for change in [
            { model.setPopPhoneMode(.turns) }, { model.setShortcut(b, for: .popPhoneHold) },
            { model.setDevice(.ting) }, { model.isRecordingShortcut = true }, { model.stop() },
        ] {
            button.press()
            #expect(keys.held != nil)
            change()
            #expect(keys.held == nil)
            hold.letGo()
            model.isRecordingShortcut = false
            model.setDevice(.popPhone)
            model.setPopPhoneMode(.hold)
        }
    }

    @Test("Presses that take turns need no listening, and Rotary presses nothing for them")
    func turns() async {
        let (model, _) = await start(.turns, [.popPhoneStart: a, .popPhoneHold: b])
        #expect(!hold.isListening && !model.pressesKeysItself)
        button.press()
        #expect(!model.press.isHeld && model.press.count == 1 && keys.log.isEmpty)
        model.stop()
    }

    @Test("With no shortcut the hold is still shown")
    func shown() async {
        let (model, _) = await start(.hold, [:])
        button.press()
        #expect(model.press.isHeld && model.isPressShown && keys.log.isEmpty)
        button.letGo()
        #expect(hold.signals == 1)
        hold.letGo()
        #expect(!model.press.isHeld)
        model.stop()
    }

    @Test("The closed menu says why shortcuts do nothing")
    func problems() async {
        let (model, _) = await start(.hold, [:])
        #expect(model.shortcutsProblem == "None")
        model.setShortcut(a, for: .popPhoneHold)
        #expect(model.shortcutsProblem == nil)
        keys.isAllowed = false
        model.checkPermission()
        #expect(model.shortcutsProblem == "Needs access")
        model.setShortcut(a, for: .popPhoneStart)
        model.setPopPhoneMode(.turns)
        #expect(model.shortcutsProblem == nil, "Karabiner presses those")
        model.stop()
    }

    @Test("Once access is allowed in System Settings, it is noticed with the menu closed")
    func allowedLater() async {
        keys.isAllowed = false
        let (model, _) = await start(.hold, [.popPhoneHold: a])
        #expect(model.needsPermission && !model.hasAskedForPermission)
        model.askForPermission()
        #expect(keys.log == ["ask"] && model.hasAskedForPermission)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(model.needsPermission)
        keys.isAllowed = true
        await model.awaitingPermission?.value
        #expect(!model.needsPermission && !model.hasAskedForPermission)
        model.stop()
    }

    @Test("Changing how it works is not shown as a press")
    func notAPress() async {
        let (model, _) = await start(.hold, [:])
        model.setPopPhoneMode(.turns)
        #expect(!model.isPressShown && model.press.count == 0)
        model.stop()
    }

    @Test("What was set before stays, and the choice is kept")
    func kept() async {
        let (model, defaults) = makeModel(old: ["shortcut.popPhone.start": a.encoded, "shortcut.popPhone.stop": b.encoded])
        #expect(model.popPhoneMode == .turns)
        #expect(model.shortcut(.popPhoneStart) == a && model.shortcut(.popPhoneStop) == b)
        #expect(model.shortcut(.popPhoneHold) == nil)
        model.setPopPhoneMode(.press)
        model.setShortcut(b, for: .popPhoneUp)
        let again = reopen(defaults)
        #expect(again.popPhoneMode == .press && again.shortcut(.popPhoneUp) == b)
        #expect(again.shortcut(.popPhoneStart) == a)
    }
}
