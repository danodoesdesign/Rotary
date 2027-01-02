import AppKit

/// The application delegate a menu bar app needs: start the model once the
/// app has launched, stop it on termination, and treat a reopen (Finder,
/// Spotlight, Launchpad, `open -a`) as the way to bring a hidden menu bar
/// item back. Subclass it and override `model`. With `MenuBarScene` the
/// whole app is:
///
/// ```swift
/// @main
/// @MainActor
/// struct ExampleApp: App {
///     @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
///     @State private var model = ExampleModel.shared
///
///     var body: some Scene {
///         MenuBarScene(model: model) { MenuContentView(model: model) }
///     }
/// }
///
/// final class AppDelegate: MenuBarAppDelegate {
///     override var model: (any MenuBarAppModel)? { ExampleModel.shared }
/// }
/// ```
@MainActor
open class MenuBarAppDelegate: NSObject, NSApplicationDelegate {
    /// The app's root model. `nil` by default so the base class can stand
    /// in for a delegate without one, as in previews and render tools.
    open var model: (any MenuBarAppModel)? { nil }

    open func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            await model?.start()
        }
    }

    open func applicationWillTerminate(_ notification: Notification) {
        model?.stop()
    }

    /// Opening the app while it is running is how the menu bar item comes back
    /// when it is hidden while disconnected. There is no window to reopen.
    open func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        model?.presence.reveal()
        return false
    }
}
