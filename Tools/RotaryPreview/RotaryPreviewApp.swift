import struct BarKit.MenuViewport
import MenuBarUI
import RotaryCore
import RotaryUI
import SwiftUI

@main
enum Launch {
    @MainActor
    static func main() {
        // The same app again, which only lets go of keys if this one can't.
        if KeyGuard.runIfAsked() { return }
        RotaryPreviewApp.main()
    }
}

/// Rotary to try out: the real menu, with real devices or pretend ones. It is
/// a separate app and leaves the installed Rotary alone.
@MainActor
struct RotaryPreviewApp: App {
    @NSApplicationDelegateAdaptor(PreviewDelegate.self) private var delegate

    var body: some Scene {
        Window(PreviewIdentity.name, id: "preview") {
            PreviewWindow(session: delegate.session)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.presented)

        MenuBarExtra(isInserted: visibility) {
            MenuViewport {
                MenuContentView(model: delegate.session.model, appName: PreviewIdentity.name)
            }
        } label: {
            // Never just the symbol: that is what the installed Rotary shows.
            Label { Text("Preview") } icon: { delegate.session.model.statusSymbol.image }
                .labelStyle(.titleAndIcon)
        }
        .menuBarExtraStyle(.window)
    }

    private var visibility: Binding<Bool> {
        let model = delegate.session.model
        return Binding(
            get: { model.isMenuBarItemVisible },
            set: { inserted in
                if !inserted, model.isMenuBarItemVisible { model.menuBarItemWasRemoved() }
            })
    }
}
