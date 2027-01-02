import SwiftUI

/// The Control Center module look: a round icon, a title, and the current
/// state beneath it. The circle fills with the accent colour when active,
/// which also marks an open option tray.
public struct ControlModuleLabel: View {
    let title: String
    let status: String
    let systemImage: String
    var isActive: Bool

    @Environment(\.isEnabled) private var isEnabled

    public init(title: String, status: String, systemImage: String, isActive: Bool = false) {
        self.title = title
        self.status = status
        self.systemImage = systemImage
        self.isActive = isActive
    }

    public var body: some View {
        VStack(spacing: MenuTheme.Metrics.moduleLabelSpacing) {
            Image(systemName: systemImage)
                .font(MenuTheme.Typography.moduleIcon)
                .foregroundStyle(isActive ? MenuTheme.Palette.onSelection : AnyShapeStyle(.primary))
                .frame(width: MenuTheme.Metrics.moduleIconSize, height: MenuTheme.Metrics.moduleIconSize)
                .background(circleStyle, in: Circle())
            VStack(spacing: MenuTheme.Metrics.moduleTextSpacing) {
                Text(title)
                    .font(MenuTheme.Typography.moduleTitle)
                Text(status)
                    .font(MenuTheme.Typography.status)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .opacity(isEnabled ? 1 : MenuTheme.Motion.disabledModule)
        .contentShape(Rectangle())
    }

    private var circleStyle: AnyShapeStyle {
        isActive ? MenuTheme.Palette.selectionFill : MenuTheme.Palette.idleFill
    }
}

#Preview {
    HStack(spacing: MenuTheme.Metrics.moduleSpacing) {
        ControlModuleLabel(title: "Rotation", status: "Landscape", systemImage: "rectangle.portrait.rotate")
        ControlModuleLabel(
            title: "Auto-rotate", status: "On", systemImage: "arrow.triangle.2.circlepath", isActive: true)
        ControlModuleLabel(title: "Layout", status: "Custom", systemImage: "rectangle.on.rectangle")
            .disabled(true)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
