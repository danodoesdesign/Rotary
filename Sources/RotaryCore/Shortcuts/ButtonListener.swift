import Foundation
import notify

/// Hears the POP Phone's button. `ButtonListener` is the real one.
@MainActor
public protocol ButtonListening: AnyObject {
    /// `onPress` is called for each press, and `onLetGo` when the phone says
    /// that it is over, which may be at once.
    func start(onPress: @escaping @MainActor () -> Void, onLetGo: @escaping @MainActor () -> Void)
    func stop()
}

/// Hears about each press from Karabiner, which is the one that catches it.
/// The rule posts a notification with every press, whether or not a shortcut
/// is set (see `KarabinerButtonRule`). Without Karabiner there is no telling.
@MainActor
public final class ButtonListener: ButtonListening {
    private let pressed: String
    private let letGo: String
    private var tokens: [Int32] = []

    /// - Parameters: The notifications the rule posts.
    public init(pressed: String, letGo: String) {
        self.pressed = pressed
        self.letGo = letGo
    }

    public convenience init(_ rule: KarabinerButtonRule) {
        self.init(pressed: rule.pressNotification, letGo: rule.letGoNotification)
    }

    public func start(onPress: @escaping @MainActor () -> Void, onLetGo: @escaping @MainActor () -> Void) {
        stop()
        listen(for: pressed, onPress)
        listen(for: letGo, onLetGo)
    }

    private func listen(for name: String, _ action: @escaping @MainActor () -> Void) {
        var token: Int32 = 0
        let status = notify_register_dispatch(name, &token, .main) { _ in
            MainActor.assumeIsolated { action() }
        }
        if status == NOTIFY_STATUS_OK { tokens.append(token) }
    }

    public func stop() {
        for token in tokens { notify_cancel(token) }
        tokens = []
    }
}
