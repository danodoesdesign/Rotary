import RotaryCore
import RotaryDevices
import Testing

@testable import RotaryUI

@MainActor
@Suite("One device at a time")
struct ChosenDeviceTests {
    @Test("It starts with the POP Phone, and remembers both choices")
    func remembers() {
        let (model, defaults) = makeModel()
        defaults.removeObject(forKey: "device")
        let fresh = reopen(defaults)
        #expect(fresh.device == .popPhone)
        #expect(fresh.tingColour == .ting)

        model.setDevice(.ting)
        model.setTingColour(.fxMic)
        let again = reopen(defaults)
        #expect(again.device == .ting)
        #expect(again.tingColour == .fxMic)
        #expect(again.deviceName == "FX-MIC")
        #expect(DeviceStageView.shape(of: again.device, in: again.tingColour).name == "FX-MIC")
    }

    @Test("The three dots choose the device and, for a Ting, its colour", arguments: DeviceMenu.Choice.allCases)
    func threeDots(_ choice: DeviceMenu.Choice) {
        let (model, defaults) = makeModel()
        model.choose(choice)
        #expect(model.choice == choice)
        #expect(model.deviceName == choice.name)
        #expect(reopen(defaults).choice == choice)
    }

    @Test("Only the chosen device is listened to, and choosing the other closes the microphone")
    func listensToOne() async {
        let (phone, ting) = (FakePhone(), FakeTing())
        let (model, _) = makeModel(phone: phone, ting: ting)
        #expect(!ting.isWatching, "not before Rotary has started")
        await model.start()
        #expect(phone.isWatching && ting.isWatching && !ting.isListening)
        model.setDevice(.ting)
        #expect(ting.isListening)
        ting.state = .connected
        #expect(model.isConnected)

        model.setDevice(.popPhone)
        #expect(!ting.isListening)
        #expect(!model.isConnected)
        #expect(model.tingState == .noAdapter)
        model.stop()
        #expect(!phone.isWatching && !ting.isWatching)
    }

    // MARK: Following the plug

    private func started(_ device: ChosenDevice, phone isPhoneIn: Bool = false, ting isTingIn: Bool = false) async
        -> (RotaryModel, FakePhone, FakeTing)
    {
        let (phone, ting) = (FakePhone(), FakeTing())
        ting.isPluggedIn = isTingIn
        let (model, _) = makeModel(device: device, phone: phone, ting: ting)
        await model.start()
        phone.plug(isPhoneIn)
        await settle(model)
        return (model, phone, ting)
    }

    /// Until the model has acted on what was plugged in or out.
    private func settle(_ model: RotaryModel) async {
        // The phone's news takes a turn of the main actor to arrive.
        try? await Task.sleep(for: .milliseconds(30))
        await model.following?.value
    }

    @Test("It switches to whichever is plugged in, and remembers it")
    func follows() async {
        let (model, phone, ting) = await started(.ting)
        #expect(model.device == .ting)
        phone.plug(true)
        await settle(model)
        #expect(model.device == .popPhone)
        #expect(model.isConnected)
        ting.isPluggedIn = true
        await settle(model)
        #expect(model.device == .ting)
        ting.isPluggedIn = false
        await settle(model)
        #expect(model.device == .popPhone, "the phone is still in")
        phone.plug(false)
        await settle(model)
        #expect(model.device == .popPhone)
        model.stop()
    }

    @Test("At the start, it goes by what is there", arguments: ChosenDevice.allCases)
    func atTheStart(chosen: ChosenDevice) async {
        let (alone, _, _) = await started(chosen, phone: chosen == .ting, ting: chosen == .popPhone)
        #expect(alone.device == chosen.other, "only the other one is in")
        alone.stop()
        let (both, _, _) = await started(chosen, phone: true, ting: true)
        #expect(both.device == chosen)
        both.stop()
    }

    @Test("A choice made by hand holds until something else is plugged in")
    func byHand() async {
        let (model, phone, ting) = await started(.popPhone, phone: true)
        model.setDevice(.ting)
        await settle(model)
        model.refresh()
        phone.plug(true)
        await settle(model)
        #expect(model.device == .ting, "it was in already")
        ting.isPluggedIn = true
        phone.plug(false)
        phone.plug(true)
        await settle(model)
        #expect(model.device == .ting, "both came at once, as with a dock")
        phone.plug(false)
        await settle(model)
        phone.plug(true)
        await settle(model)
        #expect(model.device == .popPhone)
        model.stop()
    }

    @Test("It waits until nobody is using the one it has")
    func inUse() async {
        let (model, phone, ting) = await started(.ting, ting: true)
        ting.isSqueezed = true
        phone.plug(true)
        try? await Task.sleep(for: .milliseconds(150))
        #expect(model.device == .ting)
        ting.isSqueezed = false
        for _ in 0..<200 where model.device == .ting { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(model.device == .popPhone)
        model.stop()
    }

    @Test("Switching keeps a menu bar item that would otherwise hide")
    func staysInTheMenuBar() async {
        let ting = FakeTing()
        let (model, _) = makeModel(ting: ting)
        await model.start()
        model.setConnected(true)
        model.setShowOnlyWhileConnected(true)
        model.setDevice(.ting)
        #expect(model.isMenuBarItemVisible)
        ting.state = .connected
        ting.state = .noAdapter
        #expect(!model.isMenuBarItemVisible)
        model.stop()
    }

    @Test("The waveform follows the chosen device")
    func level() {
        let ting = FakeTing()
        ting.level = 0.6
        let (model, _) = makeModel(ting: ting)
        #expect(model.deviceLevel == 0)
        model.setDevice(.ting)
        #expect(model.deviceLevel == 0.6)
    }
}
