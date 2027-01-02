import Foundation
import IOKit.hid

/// Passive, filtered connection notifications. Independent devices let the
/// manager watch arrivals without opening the device or scheduling its input.
@MainActor
public final class SiriRemoteWatcher: RemoteWatching {
    private var manager: IOHIDManager?
    private var devices: [IOHIDDevice] = []
    private var change: (@MainActor (RemoteConnection) -> Void)?
    private var listening: IOHIDDevice?
    private var receive: (@MainActor (RemoteButton, Bool) -> Void)?
    private static let exclusive = IOOptionBits(kIOHIDOptionsTypeSeizeDevice)
    public private(set) var availableButtons: Set<RemoteButton> = []
    private var edges = A1513.Edges()

    public init() {}

    isolated deinit { stop() }

    public func start(_ change: @escaping @MainActor (RemoteConnection) -> Void) {
        guard manager == nil else { return }
        self.change = change
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDManagerOptions.independentDevices.rawValue)
        self.manager = manager
        // The owner retains this watcher through stop(). All callbacks and
        // teardown run serially on the main run loop.
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerSetDeviceMatchingMultiple(manager, A1513.devices as CFArray)
        IOHIDManagerRegisterDeviceMatchingCallback(
            manager,
            { context, result, _, device in
                guard let context, result == kIOReturnSuccess else { return }
                MainActor.assumeIsolated {
                    Unmanaged<SiriRemoteWatcher>.fromOpaque(context).takeUnretainedValue().arrived(device)
                }
            }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(
            manager,
            { context, _, _, device in
                guard let context else { return }
                MainActor.assumeIsolated {
                    Unmanaged<SiriRemoteWatcher>.fromOpaque(context).takeUnretainedValue().left(device)
                }
            }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    private func arrived(_ device: IOHIDDevice) {
        guard manager != nil, !devices.contains(where: { $0 === device }),
            A1513.accepts(
                vendor: IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int,
                product: IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int,
                transport: IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String,
                consumer: IOHIDDeviceConformsTo(device, 12, 1),
                keyboard: IOHIDDeviceConformsTo(device, 1, 6) || IOHIDDeviceConformsTo(device, 1, 7))
        else { return }
        devices.append(device)
        publish()
    }

    private func left(_ device: IOHIDDevice) {
        guard let index = devices.firstIndex(where: { $0 === device }) else { return }
        devices.remove(at: index)
        publish()
    }

    private func publish() {
        silence()
        availableButtons = []
        guard devices.count == 1, let device = devices.first else {
            change?(devices.isEmpty ? .disconnected : .ambiguous)
            return
        }
        // Ask for descriptors of known controls only. No device open is
        // necessary for discovery. The A1513 can omit TV and Mic entirely.
        for filter in A1513.elements {
            let matches = IOHIDDeviceCopyMatchingElements(device, filter as CFDictionary, 0) as? [IOHIDElement] ?? []
            for element in matches {
                guard let usage = Self.usage(of: element, on: device), let button = A1513.usages[usage] else { continue }
                availableButtons.insert(button)
            }
        }
        change?(.connected)
    }

    public func refresh() {
        guard let change else { return }
        stop()
        change(.disconnected)
        start(change)
    }

    public func listenExclusively(_ receive: @escaping @MainActor (RemoteButton, Bool) -> Void) -> Bool {
        // Seize the selected Consumer Control interface only, never the
        // manager. A shared fallback would also trigger native media actions.
        guard listening == nil, devices.count == 1, let device = devices.first, !availableButtons.isEmpty,
            IOHIDDeviceOpen(device, Self.exclusive) == kIOReturnSuccess
        else { return false }
        self.receive = receive
        listening = device
        IOHIDDeviceSetInputValueMatchingMultiple(device, A1513.elements as CFArray)
        IOHIDDeviceRegisterInputValueCallback(
            device,
            { context, result, _, value in
                guard let context, result == kIOReturnSuccess else { return }
                MainActor.assumeIsolated {
                    Unmanaged<SiriRemoteWatcher>.fromOpaque(context).takeUnretainedValue().input(value)
                }
            }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        return true
    }

    private static func usage(of element: IOHIDElement, on device: IOHIDDevice) -> A1513.Usage? {
        let type = IOHIDElementGetType(element)
        guard IOHIDElementGetDevice(element) === device,
            type == kIOHIDElementTypeInput_Button || type == kIOHIDElementTypeInput_Misc,
            (1...8).contains(IOHIDElementGetReportSize(element))
        else { return nil }
        let usage = A1513.Usage(IOHIDElementGetUsagePage(element), IOHIDElementGetUsage(element))
        if usage == .init(12, 0x04), type != kIOHIDElementTypeInput_Button || IOHIDElementGetReportSize(element) != 1 {
            return nil
        }
        return usage
    }

    private func input(_ value: IOHIDValue) {
        guard let listening, let usage = Self.usage(of: IOHIDValueGetElement(value), on: listening),
            A1513.usages[usage] != nil, IOHIDValueGetLength(value) == 1
        else { return }
        let number = IOHIDValueGetIntegerValue(value)
        guard let button = edges.read(usage, number) else { return }
        receive?(button, number == 1)
    }

    public func requestVoice() -> Bool {
        guard let listening, devices.count == 1,
              let identity = IOHIDDeviceGetProperty(listening, "PhysicalDeviceUniqueID" as CFString) as? String else {return false}
        let query = IOHIDManagerCreate(kCFAllocatorDefault,IOHIDManagerOptions.independentDevices.rawValue)
        let filter: [String:Any] = [kIOHIDVendorIDKey:76,kIOHIDProductIDKey:614,
            kIOHIDTransportKey:"Bluetooth Low Energy",kIOHIDPrimaryUsagePageKey:65280,kIOHIDPrimaryUsageKey:11]
        IOHIDManagerSetDeviceMatching(query,filter as CFDictionary)
        IOHIDManagerScheduleWithRunLoop(query, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        defer { IOHIDManagerUnscheduleFromRunLoop(query, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) }
        guard let controls = IOHIDManagerCopyDevices(query) as? Set<IOHIDDevice>, controls.count == 1,
              let device = controls.first,
              IOHIDDeviceGetProperty(device,"PhysicalDeviceUniqueID" as CFString) as? String == identity,
              IOHIDDeviceOpen(device,0)==kIOReturnSuccess else {return false}
        defer { IOHIDDeviceClose(device,0) }
        var request:[UInt8]=[0x98,1]
        return IOHIDDeviceSetReport(device,kIOHIDReportTypeFeature,0x98,&request,2)==kIOReturnSuccess
    }

    public func silence() {
        guard let device = listening else { return }
        listening = nil
        receive = nil
        edges = A1513.Edges()
        IOHIDDeviceRegisterInputValueCallback(device, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(device, Self.exclusive)
    }

    public func stop() {
        silence()
        guard let manager else { return }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        self.manager = nil
        devices.removeAll()
        availableButtons = []
        change = nil
    }
}
