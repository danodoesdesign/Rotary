import Foundation

/// The connection state of a Native Union POP Phone, as seen by Rotary. Pure
/// value logic with no UI or hardware behind it; the UI observes it through the
/// model.
public struct PopPhoneState: Equatable, Sendable {
    public enum Connection: Equatable, Sendable {
        case disconnected
        case connected
    }

    public var connection: Connection

    public init(connection: Connection = .disconnected) {
        self.connection = connection
    }

    /// Whether a POP Phone is currently attached.
    public var isConnected: Bool {
        connection == .connected
    }

    /// The one-line status shown under the device name in the menu.
    public var statusText: String {
        isConnected ? "Connected" : "Not connected"
    }
}

/// The identifiers Rotary matches a POP Phone by. The USB pair drives
/// `IOKit` device matching (connection detection); the audio-device name is how
/// the same handset appears to Core Audio, used by the Wispr Flow mic-swap. Kept
/// here so both matching rules have one home. Native Union POP Phone: USB vendor
/// 11549 / product 15, Core Audio device name "Native Union POP Phone".
public enum PopPhoneIdentifier {
    public static let vendorID = 11549
    public static let productID = 15
    /// The handset's Core Audio input-device name (stable across the product
    /// line; the per-unit serial lives only in the device UID).
    public static let audioDeviceName = "Native Union POP Phone"
}

/// Watches for a POP Phone connecting or disconnecting.
///
/// The production implementation (an `IOHIDManager` device match on
/// ``PopPhoneIdentifier``) lands in the next slice. It is modelled as a
/// protocol now so the model can be built and tested against a fake, exactly as
/// Latte injects a fake display controller.
public protocol PopPhoneMonitoring: Sendable {
    /// Begins observing. `onChange` is called with each new state; it may be
    /// invoked on any thread, so the model hops to the main actor before
    /// touching UI state.
    func start(onChange: @escaping @Sendable (PopPhoneState) -> Void)
    func stop()

    /// Re-reads the current state and re-emits it via `onChange`. Optional — the
    /// live monitor implements it so the footer's Refresh re-reads the port.
    func refresh()
}

public extension PopPhoneMonitoring {
    func refresh() {}
}
