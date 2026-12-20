import MenuBarUI
import RotaryUI
import SwiftUI

@main
@MainActor
struct RotaryApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = RotaryModel.shared

    var body: some Scene {
        MenuBarExtra(isInserted: isInserted) {
            MenuContentView(model: model)
        } label: {
            Label {
                Text(RotaryAppIdentity.name)
            } icon: {
                model.statusSymbol.image
            }
        }
        .menuBarExtraStyle(.window)
    }

    /// Visibility follows the model's "only while connected" setting. macOS sets
    /// the binding to `false` when the user drags the item out of the menu bar.
    private var isInserted: Binding<Bool> {
        Binding(
            get: { model.isMenuBarItemVisible },
            set: { isInserted in
                if !isInserted, model.isMenuBarItemVisible {
                    model.menuBarItemWasRemoved()
                }
            }
        )
    }
}
