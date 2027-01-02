import SwiftUI

/// A row of Control Center style modules plus the option tray that scales out
/// from whichever `ControlModule` is expanded.
///
/// The host owns `expandedModule`; clicking a `ControlModule` toggles it with
/// `MenuTheme.Motion.reveal`. The tray builder receives the expanded module
/// and returns its content. Wrap that content in a `GlassPanel` yourself, so
/// the tray can hold anything from a `ModuleOptionPicker` to a canvas:
///
/// ```swift
/// ControlModulesView(expandedModule: $expanded) {
///     ControlModule(Module.layout, title: "Layout", status: "Above", systemImage: "rectangle.on.rectangle")
///     ControlModule(Module.rotation, title: "Rotation", status: "0°", systemImage: "rectangle.portrait.rotate")
///     ToggleControlModule(title: "Auto", status: "On", systemImage: "arrow.triangle.2.circlepath", isOn: $auto)
/// } tray: { module in
///     GlassPanel { ModuleOptionPicker(...) }
/// }
/// ```
///
/// The tray grows out of the module that opened it: the anchor is the centre
/// of that module's slot in the row, so three modules anchor at a sixth, a
/// half, and five sixths of the width.
public struct ControlModulesView<Module: Hashable & Sendable, Modules: View, Tray: View>: View {
    @Binding private var expandedModule: Module?
    private let modules: Modules
    private let tray: (Module) -> Tray

    public init(
        expandedModule: Binding<Module?>,
        @ViewBuilder modules: () -> Modules,
        @ViewBuilder tray: @escaping (Module) -> Tray
    ) {
        _expandedModule = expandedModule
        self.modules = modules()
        self.tray = tray
    }

    public var body: some View {
        // The button style and the selection go on the modules before they
        // are resolved into subviews: a subview keeps the environment of the
        // view it was extracted from, so modifiers on the row that places
        // them would never reach the buttons inside.
        Group(subviews: modules.buttonStyle(.plain).environment(\.controlModuleSelection, selection)) { subviews in
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
                HStack(alignment: .top, spacing: MenuTheme.Metrics.moduleSpacing) {
                    ForEach(subviews) { subview in
                        subview
                    }
                }
                .padding(.vertical, MenuTheme.Metrics.moduleRowVerticalPadding)

                if let module = expandedModule {
                    tray(module)
                        .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
                        .transition(MenuTheme.Motion.trayTransition(anchor: trayAnchor(for: module, in: subviews)))
                }
            }
        }
    }

    private var selection: ControlModuleSelection {
        ControlModuleSelection(
            isExpanded: { id in expandedID == id },
            toggle: { id in
                withAnimation(MenuTheme.Motion.reveal) {
                    expandedModule = expandedID == id ? nil : id.base as? Module
                }
            }
        )
    }

    private var expandedID: AnyHashable? {
        expandedModule.map { AnyHashable($0) }
    }

    /// The centre of the expanded module's slot along the top edge of the
    /// row, as `ControlModulesView` reads it from the modules' container
    /// values. Falls back to the top centre for a module that is not in the row.
    private func trayAnchor(for module: Module, in subviews: SubviewsCollection) -> UnitPoint {
        Self.trayAnchor(
            index: subviews.firstIndex { $0.containerValues.controlModuleID == AnyHashable(module) },
            count: subviews.count)
    }

    /// The anchor for the module at `index` of `count` modules.
    package static func trayAnchor(index: Int?, count: Int) -> UnitPoint {
        guard let index, count > 0 else { return .top }
        return UnitPoint(x: (Double(index) + 0.5) / Double(count), y: 0)
    }
}

/// What a `ControlModule` needs from the row it sits in: whether it is the
/// expanded one, and a way to toggle itself. Type-erased so the row's module
/// type does not leak into the environment.
struct ControlModuleSelection {
    let isExpanded: @MainActor (AnyHashable) -> Bool
    let toggle: @MainActor (AnyHashable) -> Void
}

extension EnvironmentValues {
    /// Set by `ControlModulesView` for the modules in its row; `nil` for a
    /// module shown on its own.
    @Entry var controlModuleSelection: ControlModuleSelection?
}

extension ContainerValues {
    /// The identity a `ControlModule` gives itself, so the row can find its
    /// index for the tray anchor.
    @Entry var controlModuleID: AnyHashable?
}

#Preview("Tray open") {
    enum Module: Hashable, Sendable {
        case a
        case b
    }
    enum Side: String, CaseIterable, Identifiable {
        case above = "Above"
        case below = "Below"
        case left = "Left"
        case right = "Right"

        var id: Self { self }
    }
    struct Demo: View {
        @State private var expanded: Module? = .a
        @State private var isOn = true
        @State private var side = Side.above

        var body: some View {
            ControlModulesView(expandedModule: $expanded) {
                ControlModule(Module.a, title: "Layout", status: side.rawValue, systemImage: "rectangle.on.rectangle")
                ControlModule(Module.b, title: "Rotation", status: "0°", systemImage: "rectangle.portrait.rotate")
                ToggleControlModule(
                    title: "Auto", status: isOn ? "On" : "Off", systemImage: "arrow.triangle.2.circlepath",
                    isOn: $isOn)
            } tray: { module in
                GlassPanel {
                    switch module {
                    case .a:
                        ModuleOptionPicker(
                            options: Side.allCases,
                            selection: side,
                            title: { $0.rawValue },
                            systemImage: { _ in "arrow.up" },
                            onSelect: { side = $0 }
                        )
                    case .b:
                        Text(verbatim: "Rotation options")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
    return Demo()
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
