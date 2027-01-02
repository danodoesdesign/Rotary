import AppKit
import Foundation

/// A system event that may mean the app's device has arrived, for
/// `DeviceArrivalWatcher`. Behind a protocol so tests fire it by hand.
@MainActor
public protocol ArrivalTrigger: AnyObject {
    /// Begins observing; `fire` is called on the main actor for each event.
    func start(_ fire: @escaping @MainActor () -> Void)
    func stop()
    /// Whether a refresh that found nothing is worth retrying: `false` once
    /// the system state says the device cannot be there.
    var shouldRetry: Bool { get }
}

/// Fires when the number of screens changes. Rotation changes screen geometry
/// too, so only a change in the count counts. Does not retry while the Mac
/// has a single screen, since the display cannot be attached then.
@MainActor
public final class ScreenCountTrigger: ArrivalTrigger {
    public private(set) var screenCount = NSScreen.screens.count
    private var observer: (any NSObjectProtocol)?
    private var fire: (@MainActor () -> Void)?

    public init() {}

    public var shouldRetry: Bool {
        NSScreen.screens.count >= 2
    }

    public func start(_ fire: @escaping @MainActor () -> Void) {
        guard observer == nil else { return }
        self.fire = fire
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screensChanged(count: NSScreen.screens.count)
            }
        }
    }

    public func stop() {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        observer = nil
        fire = nil
    }

    /// Fires when the count differs from the last one seen. Public so an app's
    /// tests can simulate a display being attached or removed.
    public func screensChanged(count: Int) {
        guard count != screenCount else { return }
        screenCount = count
        fire?()
    }
}

/// Fires on every post of one notification name, such as a device monitor's
/// "attached" notification, and always retries.
@MainActor
public final class NotificationTrigger: ArrivalTrigger {
    private let name: Notification.Name
    private let center: NotificationCenter
    private var observer: (any NSObjectProtocol)?

    public init(name: Notification.Name, center: NotificationCenter = .default) {
        self.name = name
        self.center = center
    }

    public var shouldRetry: Bool { true }

    public func start(_ fire: @escaping @MainActor () -> Void) {
        guard observer == nil else { return }
        observer = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                fire()
            }
        }
    }

    public func stop() {
        if let observer {
            center.removeObserver(observer)
        }
        observer = nil
    }
}
