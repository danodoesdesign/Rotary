import Testing
import os

@testable import RotaryCore

@Suite("POP Phone state")
struct PopPhoneStateTests {
    @Test("A fresh state reads as disconnected")
    func defaultsDisconnected() {
        let state = PopPhoneState()
        #expect(!state.isConnected)
        #expect(state.statusText == "Not connected")
    }

    @Test("Connecting flips the derived flags")
    func connected() {
        var state = PopPhoneState()
        state.connection = .connected
        #expect(state.isConnected)
        #expect(state.statusText == "Connected")
    }

    @Test("The POP Phone is matched by its Native Union USB identifiers")
    func identifiers() {
        #expect(PopPhoneIdentifier.vendorID == 11549)
        #expect(PopPhoneIdentifier.productID == 15)
    }

    @Test("A monitor drives the state it reports through to the observer")
    func monitorReportsState() {
        let monitor = FakePopPhoneMonitor()
        let latest = OSAllocatedUnfairLock<PopPhoneState?>(initialState: nil)
        monitor.start { state in latest.withLock { $0 = state } }

        monitor.emit(PopPhoneState(connection: .connected))
        #expect(latest.withLock { $0 }?.isConnected == true)

        monitor.emit(PopPhoneState(connection: .disconnected))
        #expect(latest.withLock { $0 }?.isConnected == false)
    }
}

/// A stand-in for the `IOHIDManager` monitor that lands in the next slice, so
/// the observation wiring can be tested without hardware — mirroring Latte's
/// injected fakes.
private final class FakePopPhoneMonitor: PopPhoneMonitoring, @unchecked Sendable {
    private var onChange: (@Sendable (PopPhoneState) -> Void)?

    func start(onChange: @escaping @Sendable (PopPhoneState) -> Void) {
        self.onChange = onChange
    }

    func stop() {
        onChange = nil
    }

    func emit(_ state: PopPhoneState) {
        onChange?(state)
    }
}
