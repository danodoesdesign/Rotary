import AppKit
import RotaryUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        DeviceStageView.prepare()
        Task {
            await RotaryModel.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        RotaryModel.shared.stop()
    }

    /// Opening Rotary while it is running is how the menu bar item comes back
    /// when it is hidden while disconnected. There is no window to reopen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        RotaryModel.shared.revealMenuBarItem()
        return false
    }
}
