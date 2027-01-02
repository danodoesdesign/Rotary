import IOKit.hid

/// The six controls on the original black Siri Remote. The mic button sends
/// ordinary button edges. Only an opted-in hold requests audio separately.
public enum RemoteButton: String, CaseIterable, Identifiable, Sendable {
    case menu, home, mic, playPause, louder, quieter
    public var id: Self { self }

    public var name: String {
        switch self {
        case .menu: "Menu"
        case .home: "TV / Home"
        case .mic: "Mic button"
        case .playPause: "Play / Pause"
        case .louder: "Volume up"
        case .quieter: "Volume down"
        }
    }
}

public enum RemoteConnection: Equatable, Sendable {
    case disconnected, connected, ambiguous
}

@MainActor
public protocol RemoteWatching: AnyObject {
    func start(_ change: @escaping @MainActor (RemoteConnection) -> Void)
    func stop()
    func refresh()
    var availableButtons: Set<RemoteButton> { get }
    func listenExclusively(_ receive: @escaping @MainActor (RemoteButton, Bool) -> Void) -> Bool
    func requestVoice() -> Bool
    func silence()
}

public extension RemoteWatching {
    func requestVoice() -> Bool { false }
}

/// A1513 Consumer Control only. Match in IOKit first, then check the device
/// before accepting it. There is no general keyboard or Bluetooth scan.
enum A1513 {
    static let vendors = [0x004C, 0x05AC]
    static let product = 0x0266
    // The live A1513 on macOS also uses a spaced spelling, unlike the SDK constant.
    static let transports = [
        kIOHIDTransportBluetoothValue, kIOHIDTransportBluetoothLowEnergyValue, "Bluetooth Low Energy",
    ]
    static var devices: [[String: Any]] {
        vendors.flatMap { vendor in
            transports.map { transport in
                [
                    kIOHIDVendorIDKey: vendor, kIOHIDProductIDKey: product,
                    kIOHIDTransportKey: transport, kIOHIDDeviceUsagePageKey: 12, kIOHIDDeviceUsageKey: 1,
                ]
            }
        }
    }

    static func accepts(vendor: Int?, product: Int?, transport: String?, consumer: Bool, keyboard: Bool) -> Bool {
        vendors.contains(vendor ?? -1) && product == Self.product
            && transports.contains(transport ?? "") && consumer && !keyboard
    }

    struct Usage: Hashable, Sendable {
        let page: UInt32
        let code: UInt32

        init(_ page: UInt32, _ code: UInt32) {
            self.page = page
            self.code = code
        }
    }

    static let usages: [Usage: RemoteButton] = [
        Usage(1, 0x86): .menu, Usage(12, 0x40): .menu,
        Usage(12, 0x223): .home,
        // The original remote also reports Microphone as a single button
        // on its Consumer Control interface. Never match the audio device.
        Usage(12, 0x04): .mic, Usage(12, 0xCF): .mic, Usage(12, 0x221): .mic,
        Usage(12, 0xCD): .playPause, Usage(12, 0xB0): .playPause, Usage(12, 0xB1): .playPause,
        Usage(12, 0xE9): .louder, Usage(12, 0xEA): .quieter,
    ]

    static var elements: [[String: Int]] {
        usages.keys.map { [kIOHIDElementUsagePageKey: Int($0.page), kIOHIDElementUsageKey: Int($0.code)] }
    }

    /// Only matching down/up pairs count. Ignore repeats and alternate reports
    /// of the same held physical control.
    struct Edges {
        private var held: [RemoteButton: Usage] = [:]
        mutating func read(_ usage: Usage, _ value: Int) -> RemoteButton? {
            guard let button = usages[usage] else { return nil }
            if value == 1, held[button] == nil {
                held[button] = usage
            } else if value == 0, held[button] == usage {
                held[button] = nil
            } else {
                return nil
            }
            return button
        }
    }
}
