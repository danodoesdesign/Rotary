import Foundation
import MenuBarUI
import os

@testable import RotaryUI

/// A login item that remembers what was written to it, so the model's
/// launch-at-login wiring can be tested without touching `SMAppService`.
final class FakeLoginItem: LoginItemManaging, @unchecked Sendable {
    private let enabled: OSAllocatedUnfairLock<Bool>

    init(isEnabled: Bool = false) {
        enabled = OSAllocatedUnfairLock(initialState: isEnabled)
    }

    var isEnabled: Bool {
        enabled.withLock { $0 }
    }

    func setEnabled(_ isEnabled: Bool) throws {
        enabled.withLock { $0 = isEnabled }
    }
}

/// A login item whose registration always fails, so the model's snap-back to
/// the real registration state can be tested.
struct FailingLoginItem: LoginItemManaging {
    struct Failure: Error {}

    var isEnabled: Bool { false }

    func setEnabled(_ isEnabled: Bool) throws {
        throw Failure()
    }
}

/// A model with a private UserDefaults suite, no monitor, and an injected login
/// item — hardware-free, and never reads the user's real preferences.
@MainActor
func makeModel(
    loginItem: any LoginItemManaging = FakeLoginItem()
) -> (model: RotaryModel, defaults: UserDefaults) {
    let suite = "RotaryUITests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    let model = RotaryModel(monitor: nil, defaults: defaults, loginItem: loginItem, systemAudio: nil, buttonRule: nil)
    return (model, defaults)
}
