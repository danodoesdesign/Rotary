import Foundation
import RotaryCore
import Testing

@testable import RotaryUI

@MainActor
@Suite("Moving the Mac's sound to a device and back")
struct SoundTests {
    private let sound = FakeSound()
    private let phone = FakePhone()
    private let ting = FakeTing()

    private func start(_ device: ChosenDevice, isAutomatic: Bool = false) async -> (RotaryModel, UserDefaults) {
        let (model, defaults) = makeModel(
            device: device, phone: phone, ting: ting, sound: sound,
            old: isAutomatic ? ["popPhoneTakesSound": true, "tingTakesInput": true] : [:])
        await model.start()
        return (model, defaults)
    }

    /// Waits for something that was set off.
    private func until(_ isDone: () -> Bool) async {
        for _ in 0..<2000 where !isDone() { try? await Task.sleep(for: .milliseconds(1)) }
    }

    /// Lets something that shouldn't happen have its chance.
    private func settle() async { try? await Task.sleep(for: .milliseconds(100)) }

    private func plugPhone(_ isIn: Bool, _ model: RotaryModel) async {
        if isIn { sound.plug(FakeSound.phone) } else { sound.unplug(FakeSound.phone) }
        phone.plug(isIn)
        await until { model.isConnected == isIn && model.sound?.available.isEmpty == !isIn }
        await settle()
    }

    private var now: [String] { [sound.input, sound.output] }

    @Test("Nothing moves by itself until that is turned on")
    func off() async {
        let (model, _) = await start(.popPhone)
        #expect(!model.popPhoneTakesSound && !model.tingTakesInput)
        await plugPhone(true, model)
        #expect(now == ["studio", "studio"])
        #expect(model.sound?.available == [.input, .output] && model.sound?.using == [])
        model.stop()
    }

    @Test("Each button moves its side of the sound to the phone, and back")
    func byHand() async {
        let (model, _) = await start(.popPhone)
        await plugPhone(true, model)
        model.sound?.toggle(.output)
        #expect(now == ["studio", "phone:out"] && model.sound?.using == [.output])
        #expect(model.sound?.usualNames[.output] == "Studio")
        model.sound?.toggle(.input)
        #expect(now == ["phone:in", "phone:out"])
        model.sound?.toggle(.output)
        #expect(now == ["phone:in", "studio"])
        model.sound?.toggle(.input)
        #expect(now == ["studio", "studio"] && model.sound?.using == [])
        model.stop()
    }

    @Test("Moved by hand, it stays when Rotary quits, and can still go back after")
    func staysByHand() async {
        let (model, defaults) = await start(.popPhone)
        await plugPhone(true, model)
        model.sound?.toggle(.output)
        model.stop()
        #expect(now == ["studio", "phone:out"])
        let again = reopen(defaults, sound: sound)
        await again.start()
        #expect(again.sound?.using == [.output])
        again.sound?.toggle(.output)
        #expect(now == ["studio", "studio"])
        again.stop()
    }

    @Test("The Ting has only a microphone to offer")
    func tingByHand() async {
        sound.plug(FakeSound.adapter)
        let (model, _) = await start(.ting)
        ting.state = .connected
        #expect(model.soundSides == [.input] && model.sound?.available == [.input])
        model.sound?.toggle(.input)
        #expect(now == ["adapter", "studio"])
        model.sound?.toggle(.input)
        #expect(now == ["studio", "studio"])
        model.stop()
    }

    @Test("With its setting on, the phone has the sound while it is plugged in")
    func automaticPhone() async {
        let (model, _) = await start(.popPhone, isAutomatic: true)
        await plugPhone(true, model)
        #expect(now == ["phone:in", "phone:out"])
        await plugPhone(false, model)
        #expect(now == ["studio", "studio"], "not what macOS picks")
        await plugPhone(true, model)
        #expect(now == ["phone:in", "phone:out"])
        model.stop()
        #expect(now == ["studio", "studio"], "quitting ends it too")
    }

    @Test("It also moves if the sound arrives after the phone does")
    func soundComesLate() async {
        let (model, _) = await start(.popPhone, isAutomatic: true)
        phone.plug(true)
        await until { model.isConnected }
        #expect(now == ["studio", "studio"])
        sound.plug(FakeSound.phone)
        await until { sound.output == "phone:out" }
        #expect(now == ["phone:in", "phone:out"])
        model.stop()
    }

    @Test("Turning the setting on moves it at once, and turning it off goes back")
    func setting() async {
        let (model, defaults) = await start(.popPhone)
        await plugPhone(true, model)
        model.setPopPhoneTakesSound(true)
        #expect(now == ["phone:in", "phone:out"] && defaults.bool(forKey: "popPhoneTakesSound"))
        model.setPopPhoneTakesSound(false)
        #expect(now == ["studio", "studio"])
        model.stop()
    }

    @Test("Something else picked in macOS meanwhile stands")
    func pickedElsewhere() async {
        let (model, _) = await start(.popPhone, isAutomatic: true)
        await plugPhone(true, model)
        sound.pick(input: "BuiltInMicrophoneDevice")
        await settle()
        #expect(model.sound?.using == [.output])
        #expect(now == ["BuiltInMicrophoneDevice", "phone:out"], "it isn't taken again")
        await plugPhone(false, model)
        #expect(now == ["BuiltInMicrophoneDevice", "studio"])
        model.stop()
    }

    @Test("Without a shortcut the Ting only takes the input while squeezed")
    func automaticTing() async {
        sound.plug(FakeSound.adapter)
        let (model, _) = await start(.ting, isAutomatic: true)
        #expect(now == ["studio", "studio"], "the adapter alone isn't a Ting")
        ting.state = .connected
        #expect(now == ["studio", "studio"])
        ting.isSqueezed = true
        #expect(now == ["adapter", "studio"])
        ting.isSqueezed = false
        #expect(now == ["studio", "studio"])
        ting.isSqueezed = true
        ting.state = .unsure
        #expect(now == ["studio", "studio"], "it went, though the adapter stayed")
        ting.state = .connected
        model.setDevice(.popPhone)
        #expect(now == ["studio", "studio"], "another device was chosen")
        model.stop()
    }

    @Test("Each squeeze borrows only the input, even with the old always-on setting", arguments: [true, false])
    func oneChangeEachWay(automatic: Bool) async {
        sound.plug(FakeSound.adapter)
        let keys = FakeKeys()
        let (model, _) = makeModel(
            device: .ting, ting: ting, keys: keys, sound: sound, audio: FakeMicrophones(sound),
            old: ["tingTakesInput": automatic])
        model.setTingMode(.press)
        for slot in [ShortcutSlot.tingStart, .tingEnd] {
            model.setShortcut(KeyboardShortcutSpec(keyCode: 97, modifiers: [.control]), for: slot)
        }
        await model.start()
        ting.state = .connected
        #expect(sound.selected.isEmpty)
        for (index, previous) in ["studio", "BuiltInMicrophoneDevice"].enumerated() {
            sound.pick(input: previous)
            await settle()
            ting.isSqueezed = true
            await until { keys.taps.count == index * 2 + 1 }
            #expect(now == ["adapter", "studio"])
            ting.isSqueezed = false
            #expect(keys.taps.count == index * 2 + 2)
            await until { sound.input == previous }
            #expect(now == [previous, "studio"])
        }
        model.stop()
        #expect(sound.selected == ["adapter", "studio", "adapter", "BuiltInMicrophoneDevice"])
    }

    @Test("An automatic input saved by the old version is handed back at launch")
    func oldAutomaticInput() async {
        sound.plug(FakeSound.adapter)
        sound.input = "adapter"
        let old = #"{"usual":["input","studio"],"taken":["input",{"isAutomatic":true,"device":"USB Audio Device"}]}"#
        let (model, _) = makeModel(
            device: .ting, ting: ting, keys: FakeKeys(), sound: sound, audio: FakeMicrophones(sound),
            old: ["tingTakesInput": true, "soundMemory": old, "tingMode": "press",
                  "shortcut.ting.start": "8388608:m", "shortcut.ting.end": "8388608:m"])
        await model.start()
        ting.state = .connected
        #expect(model.hasShortcut)
        #expect(now == ["studio", "studio"])
        #expect(sound.selected == ["studio"])
        model.stop()
    }

    @Test("After a crash, it still knows what to go back to")
    func crash() async {
        let (model, defaults) = await start(.popPhone, isAutomatic: true)
        await plugPhone(true, model)
        #expect(now == ["phone:in", "phone:out"])
        // It never stopped. Another one starts with the phone still there.
        let monitor = FakePhone()
        let again = reopen(defaults, phone: monitor, sound: sound)
        await again.start()
        monitor.plug(true)
        await until { again.isConnected }
        #expect(now == ["phone:in", "phone:out"])
        again.stop()
        #expect(now == ["studio", "studio"])
    }

    @Test("Left on a device with nothing written down, it goes back to the Mac's own")
    func leftOver() async {
        sound.plug(FakeSound.phone)
        sound.input = "phone:in"
        let (model, _) = await start(.popPhone)
        #expect(model.sound?.using == [.input] && model.sound?.usualNames[.input] == "Mac Microphone")
        model.sound?.toggle(.input)
        #expect(sound.input == "BuiltInMicrophoneDevice")
        model.stop()
    }
}
