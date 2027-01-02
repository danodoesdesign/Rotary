import AppKit
import RotaryUI

@MainActor
final class PreviewDelegate: NSObject, NSApplicationDelegate {
    let session = PreviewSession.live()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.applicationIconImage = PreviewIcon.image()
        DeviceStageView.prepare()
        session.start()
        NSApplication.shared.activate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        session.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        session.model.revealMenuBarItem()
        return true
    }

    /// It stays in the menu bar, as Rotary does.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
