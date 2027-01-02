import SwiftUI

/// One choice inside a module tray: a small round icon with a caption. The
/// accent circle marks the selected one.
public struct ModuleOptionButton: View {
    let title: String
    let systemImage: String
    var iconRotation: Angle
    var accessibilityLabel: String?
    let isSelected: Bool
    let action: () -> Void

    public init(
        title: String,
        systemImage: String,
        iconRotation: Angle = .zero,
        accessibilityLabel: String? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.iconRotation = iconRotation
        self.accessibilityLabel = accessibilityLabel
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: MenuTheme.Metrics.optionLabelSpacing) {
                Image(systemName: systemImage)
                    .font(MenuTheme.Typography.optionIcon)
                    .rotationEffect(iconRotation)
                    // Explicit colours rather than hierarchical styles: inside a
                    // glass panel those turn vibrant and wash out to white, so the
                    // idle circle is `idleFillOnGlass` and the idle glyph the plain
                    // label colour.
                    .foregroundStyle(
                        isSelected ? MenuTheme.Palette.onSelection : AnyShapeStyle(Color(nsColor: .labelColor))
                    )
                    .frame(width: MenuTheme.Metrics.optionIconSize, height: MenuTheme.Metrics.optionIconSize)
                    .background(
                        isSelected ? MenuTheme.Palette.selectionFill : MenuTheme.Palette.idleFillOnGlass,
                        in: Circle()
                    )
                Text(title)
                    .font(MenuTheme.Typography.status)
                    .foregroundStyle(Color(nsColor: isSelected ? .labelColor : .secondaryLabelColor))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel ?? title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    HStack(alignment: .top, spacing: MenuTheme.Metrics.moduleSpacing) {
        ModuleOptionButton(title: "Above", systemImage: "arrow.up", isSelected: true) {}
        ModuleOptionButton(
            title: "90°", systemImage: "display", iconRotation: .degrees(90), accessibilityLabel: "Portrait 90°",
            isSelected: false
        ) {}
    }
    .frame(width: MenuTheme.Metrics.width / 2)
    .padding()
}
