import Foundation
import IOKit

/// Live detection of a Native Union POP Phone attaching or detaching, by
/// watching the IO registry for its USB device node (`IOUSBHostDevice`, matched
/// on ``PopPhoneIdentifier`` — `idVendor` / `idProduct`).
///
/// Detection only: this matches the device *node* in the registry and never
/// opens it for input, so it needs no Input Monitoring permission. (Owning the
/// button — which does need it — is a later slice.) All work happens on the main
/// run loop, so the type is main-thread-confined; `@unchecked Sendable` reflects
/// that rather than promising general thread-safety.
public final class IOKitPopPhoneMonitor: PopPhoneMonitoring, @unchecked Sendable {
    private let vendorID: Int
    private let productID: Int

    private var notifyPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private var removedIterator: io_iterator_t = 0
    private var onChange: (@Sendable (PopPhoneState) -> Void)?
    private var lastConnected: Bool?

    public init(
        vendorID: Int = PopPhoneIdentifier.vendorID,
        productID: Int = PopPhoneIdentifier.productID
    ) {
        self.vendorID = vendorID
        self.productID = productID
    }

    public func start(onChange: @escaping @Sendable (PopPhoneState) -> Void) {
        self.onChange = onChange

        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        let source = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)

        let context = Unmanaged.passUnretained(self).toOpaque()
        // A non-capturing C callback; it recovers `self` from the refcon. Both
        // attach and detach route here and simply re-read the current state.
        let handle: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            let monitor = Unmanaged<IOKitPopPhoneMonitor>.fromOpaque(refcon).takeUnretainedValue()
            monitor.drain(iterator)
            monitor.recompute()
        }

        _ = IOServiceAddMatchingNotification(
            port, kIOFirstMatchNotification, makeMatchingDictionary(),
            handle, context, &addedIterator)
        drain(addedIterator)  // arms the notification (and clears already-present matches)

        _ = IOServiceAddMatchingNotification(
            port, kIOTerminatedNotification, makeMatchingDictionary(),
            handle, context, &removedIterator)
        drain(removedIterator)

        recompute()  // emit the initial state
    }

    public func refresh() {
        lastConnected = nil
        recompute()
    }

    public func stop() {
        if addedIterator != 0 { IOObjectRelease(addedIterator); addedIterator = 0 }
        if removedIterator != 0 { IOObjectRelease(removedIterator); removedIterator = 0 }
        if let port = notifyPort {
            let source = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            IONotificationPortDestroy(port)
            notifyPort = nil
        }
        onChange = nil
        lastConnected = nil
    }

    // MARK: - IOKit plumbing

    /// A fresh matching dictionary each call: `IOServiceAddMatchingNotification`
    /// consumes a reference to the one it's handed.
    private func makeMatchingDictionary() -> CFDictionary {
        let dictionary = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
        dictionary["idVendor"] = vendorID
        dictionary["idProduct"] = productID
        return dictionary as CFDictionary
    }

    private func drain(_ iterator: io_iterator_t) {
        var object = IOIteratorNext(iterator)
        while object != 0 {
            IOObjectRelease(object)
            object = IOIteratorNext(iterator)
        }
    }

    private func isConnectedNow() -> Bool {
        let dictionary = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
        dictionary["idVendor"] = vendorID
        dictionary["idProduct"] = productID
        var iterator: io_iterator_t = 0
        guard
            IOServiceGetMatchingServices(kIOMainPortDefault, dictionary as CFDictionary, &iterator)
                == KERN_SUCCESS
        else { return false }
        defer { IOObjectRelease(iterator) }
        let match = IOIteratorNext(iterator)
        guard match != 0 else { return false }
        IOObjectRelease(match)
        return true
    }

    private func recompute() {
        let connected = isConnectedNow()
        guard lastConnected != connected else { return }
        lastConnected = connected
        onChange?(PopPhoneState(connection: connected ? .connected : .disconnected))
    }
}
