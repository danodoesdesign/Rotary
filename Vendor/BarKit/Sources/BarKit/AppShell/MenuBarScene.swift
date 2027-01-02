import SwiftUI

/// The one scene a menu bar app has: a window-style `MenuBarExtra` labelled
/// with the app's name and status symbol, inserted while the model's
/// presence says the item is visible. The app supplies the menu content.
public struct MenuBarScene<Model: MenuBarAppModel, Content: View>: Scene {
    private let model: Model
    private let content: () -> Content

    public init(model: Model, @ViewBuilder content: @escaping () -> Content) {
        self.model = model
        self.content = content
    }

    public var body: some Scene {
        MenuBarExtra(isInserted: model.presence.isInserted) {
            content()
        } label: {
            Label {
                Text(verbatim: model.identity.name)
            } icon: {
                if model.statusSymbolShowsActivity {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    model.statusSymbol.image
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
