import AppKit
import RotaryCore
import Testing

@testable import RotaryUI

@MainActor
@Suite("Shortcuts")
struct ShortcutTests {
    private let f6 = KeyboardShortcutSpec(keyCode: 97, modifiers: [.control])
    private let f7 = KeyboardShortcutSpec(keyCode: 98, modifiers: [.control])

    @Test("Each moment has its own, and all are remembered")
    func onePerMoment() {
        let (model, defaults) = makeModel()
        #expect(model.slots == [.popPhoneStart, .popPhoneStop])
        #expect(model.slots.map { model.shortcut($0)?.displayString } == ["⌥⌘P", "⌥⌘P"])
        model.setShortcut(f6, for: .popPhoneStart)
        model.setShortcut(nil, for: .popPhoneStop)
        model.setDevice(.ting)
        #expect(model.slots == [.tingHold])
        #expect(!model.hasShortcut, "nothing until it is recorded")
        model.setShortcut(f6, for: .tingHold)
        model.setTingMode(.press)
        #expect(model.slots == [.tingStart, .tingEnd])
        #expect(!model.hasShortcut)
        model.setShortcut(f7, for: .tingEnd)
        #expect(model.hasShortcut)

        let again = reopen(defaults)
        #expect(again.tingMode == .press)
        #expect(ShortcutSlot.allCases.map(again.shortcut) == [f6, nil, nil, nil, nil, f6, nil, f7])
    }

    // MARK: What was set before

    @Test("The POP Phone's one shortcut started and stopped, and still does")
    func fromOnePhoneShortcut() {
        let (_, defaults) = makeModel(old: ["shortcut.popPhone": f6.encoded])
        let model = reopen(defaults)
        #expect(model.shortcut(.popPhoneStart) == f6)
        #expect(model.shortcut(.popPhoneStop) == f6)
    }

    @Test("The Ting's one shortcut is held, or pressed at both ends", arguments: ["hold", "toggle", nil])
    func fromOneTingShortcut(mode: String?) {
        var old: [String: Any] = ["shortcut.ting": f6.encoded]
        old["tingMode"] = mode
        let (model, defaults) = makeModel(device: .ting, old: old)
        let isPressed = mode == "toggle"
        #expect(model.tingMode == (isPressed ? .press : .hold))
        #expect(model.slots.allSatisfy { model.shortcut($0) == f6 })
        // Once only: what is cleared stays cleared.
        for slot in model.slots { model.setShortcut(nil, for: slot) }
        #expect(!reopen(defaults).hasShortcut)
    }

    @Test("One that was switched off becomes none", arguments: ChosenDevice.allCases)
    func offBecomesNone(device: ChosenDevice) {
        let (model, _) = makeModel(
            device: device,
            old: [
                "popPhoneShortcutOn": false, "tingShortcutOn": false, "shortcut.popPhone": f6.encoded,
                "shortcut.ting": f6.encoded,
            ])
        #expect(!model.hasShortcut)
    }

    @Test("What Connections was set to carries over, whichever app it started", arguments: ["wisprFlow", "other"])
    func fromConnections(app: String) {
        let (model, _) = makeModel(old: ["activeConnection": app, "shortcut.\(app)": f6.encoded])
        #expect(model.slots.allSatisfy { model.shortcut($0) == f6 })
    }

    @Test("A connection that was off stays off", arguments: ["activeConnection", "enabledConnections"])
    func offStaysOff(key: String) {
        #expect(!makeModel(old: [key: ""]).model.hasShortcut)
    }

    @Test("The oldest settings carry over")
    func oldest() {
        let old: [String: Any] = ["wisprFlowEnabled": false, "buttonShortcut": f6.encoded]
        #expect(!makeModel(old: old).model.hasShortcut)
        #expect(makeModel(old: ["buttonShortcut": f6.encoded]).model.shortcut(.popPhoneStart) == f6)
    }

    // MARK: The handle

    private func squeezed(_ mode: TingShortcutMode = .hold) async throws -> (RotaryModel, FakeTing, FakeKeys) {
        let (ting, keys) = (FakeTing(), FakeKeys())
        let (model, _) = makeModel(device: .ting, ting: ting, keys: keys)
        model.setTingMode(mode)
        model.setShortcut(f6, for: mode == .press ? .tingStart : .tingHold)
        model.setShortcut(f7, for: .tingEnd)
        await model.start()
        ting.state = .connected
        ting.isSqueezed = true
        for _ in 0..<1000 where keys.log.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        return (model, ting, keys)
    }

    @Test("Squeezing holds the keys down, and letting go lets go of them")
    func holds() async throws {
        let (model, ting, keys) = try await squeezed()
        #expect(keys.held == f6.chord)
        ting.isSqueezed = false
        #expect(keys.log == ["press", "release"])
        model.stop()
    }

    @Test("Press once taps the assigned shortcut on squeeze and ignores a saved release shortcut")
    func tap() async throws {
        let (model, ting, keys) = try await squeezed(.tap)
        defer { model.stop() }
        #expect(model.slots == [.tingHold])
        #expect(keys.taps == [f6.chord] && keys.held == nil)
        ting.isSqueezed = false
        #expect(keys.taps == [f6.chord])
        model.setTingMode(.hold)
        #expect(model.shortcut(.tingHold) == f6)
        model.setTingMode(.press)
        #expect(model.shortcut(.tingEnd) == f7)
    }

    @Test("A quick tap survives the microphone delay, unless cancelled or disconnected",
          arguments: ["release", "disconnect", "edit"])
    func quickTap(ending: String) async throws {
        let (ting, keys) = (FakeTing(), FakeKeys())
        let (model, defaults) = makeModel(device: .ting, ting: ting, keys: keys)
        model.setTingMode(.tap)
        model.setShortcut(f6, for: .tingHold)
        #expect(reopen(defaults).tingMode == .tap)
        await model.start()
        defer { model.stop() }
        ting.state = .connected
        ting.isSqueezed = true
        ting.isSqueezed = false
        if ending == "disconnect" { ting.state = .noAdapter }
        if ending == "edit" { model.setTingMode(.hold) }
        try await Task.sleep(for: .milliseconds(250))
        #expect(keys.taps == (ending == "release" ? [f6.chord] : []))
        #expect(keys.held == nil)
    }

    @Test("Or one is pressed at the start and another at the end")
    func startAndEnd() async throws {
        let (model, ting, keys) = try await squeezed(.press)
        #expect(keys.taps == [f6.chord])
        ting.isSqueezed = false
        #expect(keys.taps == [f6.chord, f7.chord])
        #expect(keys.held == nil)
        model.stop()
    }

    @Test(
        "Nothing leaves the keys down",
        arguments: ["quit", "other device", "cleared", "new shortcut", "new mode", "recording"])
    func neverLeftDown(what: String) async throws {
        let (model, ting, keys) = try await squeezed()
        switch what {
        case "quit": model.stop()
        case "other device": model.setDevice(.popPhone)
        case "cleared": model.setShortcut(nil, for: .tingHold)
        case "new shortcut": model.setShortcut(f7, for: .tingHold)
        case "new mode": model.setTingMode(.press)
        default: model.isRecordingShortcut = true
        }
        #expect(keys.held == nil)
        #expect(keys.log == ["press", "release"])
        ting.isSqueezed = false
        #expect(keys.log == ["press", "release"], "and only once")
        model.stop()
    }

    @Test("It does nothing when none is set")
    func none() async throws {
        let (ting, keys) = (FakeTing(), FakeKeys())
        let (model, _) = makeModel(device: .ting, ting: ting, keys: keys)
        await model.start()
        ting.isSqueezed = true
        try await Task.sleep(for: .milliseconds(200))
        ting.isSqueezed = false
        #expect(keys.log.isEmpty)
        model.stop()
    }
}
