import SwiftUI

extension MenuBarPresence {
    /// Visibility for `MenuBarExtra(isInserted:)`. macOS sets the binding to
    /// `false` when the user ⌘-drags the item out of the menu bar; that is
    /// forwarded to `itemWasRemoved()` only while the item is shown, so a
    /// hide driven by the setting itself is never mistaken for a removal.
    public var isInserted: Binding<Bool> {
        Binding(
            get: { self.isVisible },
            set: { isInserted in
                if !isInserted, self.isVisible {
                    self.itemWasRemoved()
                }
            }
        )
    }
}
