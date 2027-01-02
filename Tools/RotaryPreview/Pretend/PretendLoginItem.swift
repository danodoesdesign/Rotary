import MenuBarUI
import Synchronization

/// Remembers the switch and does nothing else: a preview should never start
/// itself at login.
final class PretendLoginItem: LoginItemManaging {
    private let isOn = Mutex(false)

    var isEnabled: Bool { isOn.withLock { $0 } }

    func setEnabled(_ isEnabled: Bool) throws {
        isOn.withLock { $0 = isEnabled }
    }
}
