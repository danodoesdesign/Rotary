import Foundation
import RotaryCore
import Testing

@testable import RotaryUI

@MainActor
@Suite("Showing a press")
struct PressTests {
    private let ting = FakeTing()
    private let button = FakeButton()
    private let keys = FakeKeys()

    private func start(_ device: ChosenDevice, shortcut: Bool = false) async -> RotaryModel {
        let defaults = emptyDefaults()
        defaults.set(device.rawValue, forKey: "device")
        let model = RotaryModel(
            monitor: nil, defaults: defaults, loginItem: FakeLoginItem(), systemAudio: nil, buttonRule: nil,
            ting: ting, keys: keys, button: button, buttonHold: nil, radio: nil, pressLingers: .milliseconds(20))
        if !shortcut { for slot in ShortcutSlot.allCases { model.setShortcut(nil, for: slot) } }
        await model.start()
        ting.state = .connected
        return model
    }

    private func gone(_ model: RotaryModel) async -> Bool {
        for _ in 0..<2000 where model.isPressShown { try? await Task.sleep(for: .milliseconds(1)) }
        return !model.isPressShown
    }

    @Test("Each press of the button is a quick one, even with no shortcut set")
    func phone() async {
        let model = await start(.popPhone)
        #expect(!model.isPressShown)
        button.press()
        #expect(model.press.count == 1 && !model.press.isHeld)
        #expect(model.isPressShown)
        #expect(await gone(model))
        button.press()
        #expect(model.press.count == 2 && model.isPressShown)
        model.stop()
        #expect(!button.isListening && !model.isPressShown)
    }

    @Test("A squeeze is shown for as long as it lasts, even with no shortcut set")
    func handle() async throws {
        let model = await start(.ting)
        ting.isSqueezed = true
        #expect(model.press.isHeld)
        try await Task.sleep(for: .milliseconds(80))
        #expect(model.isPressShown, "it stays")
        #expect(keys.log.isEmpty)
        ting.isSqueezed = false
        #expect(!model.press.isHeld)
        #expect(await gone(model))
        #expect(model.press.count == 1)
        model.stop()
    }

    @Test("Only the chosen device's presses are shown")
    func otherDevice() async {
        let model = await start(.ting)
        button.press()
        #expect(model.press.count == 0)
        ting.isSqueezed = true
        model.setDevice(.popPhone)
        #expect(!model.press.isHeld && !model.isPressShown, "nothing is left held")
        model.stop()
    }

    @Test("Quitting while it is squeezed leaves nothing held")
    func quit() async {
        let model = await start(.ting, shortcut: true)
        ting.isSqueezed = true
        model.stop()
        #expect(!model.press.isHeld && !model.isPressShown)
    }
}
