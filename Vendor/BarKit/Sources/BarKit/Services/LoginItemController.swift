import OSLog
import Observation

/// The launch-at-login switch's state. `SMAppService` is the source of truth:
/// the controller registers or unregisters, then re-reads the real status, so
/// a failed registration cannot leave the switch showing on. Nothing is
/// stored in preferences, where a copy could only drift.
@Observable
@MainActor
public final class LoginItemController {
    /// Mirrors the real registration; updated after every change.
    public private(set) var isEnabled: Bool
    /// The last registration failure, cleared by the next success.
    public private(set) var lastError: String?

    private let loginItem: any LoginItemManaging
    private let logger: Logger

    public init(loginItem: any LoginItemManaging = SMAppServiceLoginItem(), identity: AppIdentity) {
        self.loginItem = loginItem
        logger = identity.logger(category: "login-item")
        isEnabled = loginItem.isEnabled
    }

    /// Registers or unregisters the login item, then reflects the real status.
    public func setEnabled(_ isEnabled: Bool) {
        do {
            try loginItem.setEnabled(isEnabled)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            logger.error("Login item change failed: \(error.localizedDescription, privacy: .public)")
        }
        self.isEnabled = loginItem.isEnabled
    }
}
