import SwiftUI

/// One expandable module in a `ControlModulesView`: clicking it opens its
/// tray and fills its circle. An optional context menu offers the same
/// choices on right-click.
public struct ControlModule<Module: Hashable & Sendable, ContextMenu: View>: View {
    private let module: Module
    private let title: String
    private let status: String
    private let systemImage: String
    private let accessibilityHint: String?
    private let contextMenu: ContextMenu
    private let hasContextMenu: Bool

    @Environment(\.controlModuleSelection) private var selection

    public init(
        _ module: Module,
        title: String,
        status: String,
        systemImage: String,
        accessibilityHint: String? = nil,
        @ViewBuilder contextMenu: () -> ContextMenu
    ) {
        self.module = module
        self.title = title
        self.status = status
        self.systemImage = systemImage
        self.accessibilityHint = accessibilityHint
        self.contextMenu = contextMenu()
        self.hasContextMenu = ContextMenu.self != EmptyView.self
    }

    public var body: some View {
        Button(action: toggle) {
            ControlModuleLabel(title: title, status: status, systemImage: systemImage, isActive: isExpanded)
        }
        .accessibilityValue(status)
        .accessibilityHint(accessibilityHint ?? "")
        .modifier(OptionalContextMenu(isPresent: hasContextMenu, menu: contextMenu))
        .containerValue(\.controlModuleID, AnyHashable(module))
    }

    private var isExpanded: Bool {
        selection?.isExpanded(AnyHashable(module)) ?? false
    }

    private func toggle() {
        selection?.toggle(AnyHashable(module))
    }
}

extension ControlModule where ContextMenu == EmptyView {
    /// A module with no right-click menu.
    public init(
        _ module: Module,
        title: String,
        status: String,
        systemImage: String,
        accessibilityHint: String? = nil
    ) {
        self.init(
            module, title: title, status: status, systemImage: systemImage, accessibilityHint: accessibilityHint
        ) {
            EmptyView()
        }
    }
}

/// A module that toggles a setting in place rather than opening a tray; the
/// circle fills while it is on.
public struct ToggleControlModule<ContextMenu: View>: View {
    private let title: String
    private let status: String
    private let systemImage: String
    @Binding private var isOn: Bool
    private let contextMenu: ContextMenu
    private let hasContextMenu: Bool

    public init(
        title: String,
        status: String,
        systemImage: String,
        isOn: Binding<Bool>,
        @ViewBuilder contextMenu: () -> ContextMenu
    ) {
        self.title = title
        self.status = status
        self.systemImage = systemImage
        _isOn = isOn
        self.contextMenu = contextMenu()
        self.hasContextMenu = ContextMenu.self != EmptyView.self
    }

    public var body: some View {
        Button(action: toggle) {
            ControlModuleLabel(title: title, status: status, systemImage: systemImage, isActive: isOn)
        }
        .accessibilityValue(status)
        .accessibilityAddTraits(.isToggle)
        .modifier(OptionalContextMenu(isPresent: hasContextMenu, menu: contextMenu))
    }

    private func toggle() {
        withAnimation(MenuTheme.Motion.quick) {
            isOn.toggle()
        }
    }
}

extension ToggleControlModule where ContextMenu == EmptyView {
    /// A toggle module with no right-click menu.
    public init(title: String, status: String, systemImage: String, isOn: Binding<Bool>) {
        self.init(title: title, status: status, systemImage: systemImage, isOn: isOn) {
            EmptyView()
        }
    }
}

/// Attaches a context menu only when the module was given one, so a module
/// without choices does not register an empty menu.
private struct OptionalContextMenu<Menu: View>: ViewModifier {
    let isPresent: Bool
    let menu: Menu

    func body(content: Content) -> some View {
        if isPresent {
            content.contextMenu { menu }
        } else {
            content
        }
    }
}

#Preview {
    @Previewable @State var isOn = true
    HStack(alignment: .top, spacing: MenuTheme.Metrics.moduleSpacing) {
        ControlModule("layout", title: "Layout", status: "Above", systemImage: "rectangle.on.rectangle") {
            Toggle(isOn: .constant(true)) { Text(verbatim: "Above") }
            Toggle(isOn: .constant(false)) { Text(verbatim: "Below") }
        }
        ControlModule(
            "rotation", title: "Rotation", status: "0°", systemImage: "rectangle.portrait.rotate",
            accessibilityHint: "Shows the four rotations"
        )
        .disabled(true)
        ToggleControlModule(
            title: "Auto", status: isOn ? "On" : "Off", systemImage: "arrow.triangle.2.circlepath", isOn: $isOn)
    }
    .buttonStyle(.plain)
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
