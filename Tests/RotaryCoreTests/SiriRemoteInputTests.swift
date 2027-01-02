import IOKit.hid
import Testing

@testable import RotaryCore

@Suite("A1513 Bluetooth input filters")
struct SiriRemoteInputTests {
    @Test("Only the Apple A1513 Consumer Control over Bluetooth, excluding keyboards")
    func matching() {
        #expect(A1513.devices.count == 6)
        for item in A1513.devices {
            #expect(item[kIOHIDProductIDKey] as? Int == 0x266)
            #expect(item[kIOHIDDeviceUsagePageKey] as? Int == 12)
            #expect(item[kIOHIDDeviceUsageKey] as? Int == 1)
            #expect(
                A1513.accepts(
                    vendor: item[kIOHIDVendorIDKey] as? Int, product: 0x266,
                    transport: item[kIOHIDTransportKey] as? String, consumer: true, keyboard: false))
        }
        #expect(Set(A1513.vendors) == [0x4C, 0x5AC])
        #expect(Set(A1513.transports) == ["Bluetooth", "BluetoothLowEnergy", "Bluetooth Low Energy"])
        func accepts(
            _ vendor: Int = 76, product: Int = 614, transport: String = "Bluetooth",
            consumer: Bool = true, keyboard: Bool = false
        ) -> Bool {
            A1513.accepts(
                vendor: vendor, product: product, transport: transport, consumer: consumer, keyboard: keyboard)
        }
        #expect(accepts(0x004C, product: 0x0266, transport: "Bluetooth Low Energy"))
        #expect(!accepts(transport: "Bluetooth Low Energy keyboard"))
        #expect(!accepts(0))
        #expect(!accepts(product: 0x26D))
        #expect(!accepts(transport: "USB"))
        #expect(!accepts(consumer: false))
        #expect(!accepts(keyboard: true))
    }

    @Test("One pair per held button, ignoring other input and mixed aliases")
    func buttons() {
        var edges = A1513.Edges()
        #expect(A1513.elements.count == 11)
        #expect(Set(A1513.usages.values) == Set(RemoteButton.allCases))
        #expect(A1513.usages[.init(12, 0x223)] == .home)
        #expect(A1513.usages[.init(12, 0x04)] == .mic)
        #expect(A1513.usages[.init(12, 0xCF)] == .mic)
        #expect(A1513.usages[.init(12, 0x221)] == .mic)
        for (usage, button) in A1513.usages {
            for value in [-1, 0, 2] { #expect(edges.read(usage, value) == nil) }
            #expect(edges.read(usage, 1) == button)
            #expect(edges.read(usage, 1) == nil)
            #expect(edges.read(usage, 0) == button)
            #expect(edges.read(usage, 0) == nil)
        }
        #expect(edges.read(.init(12, 0xCF), 1) == .mic)
        #expect(edges.read(.init(12, 0x221), 0) == nil)
        #expect(edges.read(.init(12, 0xCF), 0) == .mic)
        for ignored in [A1513.Usage(7, 4), .init(1, 0x30), .init(12, 0x29D), .init(0xFF00, 1)] {
            #expect(edges.read(ignored, 1) == nil)
            #expect(edges.read(ignored, 0) == nil)
        }
    }
}
