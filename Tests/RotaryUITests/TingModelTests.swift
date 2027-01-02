import RotaryCore
import Testing

@testable import RotaryUI

@MainActor
@Suite("The Ting in Rotary's model")
struct TingModelTests {
    @Test("The menu follows what is known about the Ting")
    func follows() async {
        let ting = FakeTing()
        let (model, _) = makeModel(device: .ting, ting: ting)
        await model.start()
        #expect(model.tingState == .noAdapter)
        ting.state = .unsure
        #expect(model.tingState == .unsure)
        ting.state = .connected
        #expect(model.isConnected)
        #expect(model.deviceName == "Ting FX")
    }

    @Test("Refresh looks again")
    func refresh() async {
        let ting = FakeTing()
        let (model, _) = makeModel(device: .ting, ting: ting)
        await model.start()
        model.refresh()
        #expect(ting.refreshes == 1)
    }

    @Test("A connected Ting shows a hidden menu bar item, its adapter alone does not")
    func showsTheItem() async {
        let ting = FakeTing()
        let (model, _) = makeModel(device: .ting, ting: ting)
        await model.start()
        ting.state = .connected
        model.setShowOnlyWhileConnected(true)
        ting.state = .unsure
        #expect(!model.isMenuBarItemVisible)
        ting.state = .connected
        #expect(model.isMenuBarItemVisible)
        ting.state = .asleep
        #expect(!model.isMenuBarItemVisible)
    }
}
