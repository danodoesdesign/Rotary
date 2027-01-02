import SwiftUI

/// A round symbol swatch, as used by `MenuBarIconPicker`: the accent circle
/// marks the selected one.
public struct IconChoiceButton: View {
    let systemImage: String
    let accessibilityLabel: String
    let isSelected: Bool
    let action: () -> Void

    public init(systemImage: String, accessibilityLabel: String, isSelected: Bool, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(MenuTheme.Typography.choiceIcon)
                .foregroundStyle(isSelected ? MenuTheme.Palette.onSelection : AnyShapeStyle(.primary))
                .frame(width: MenuTheme.Metrics.iconChoiceSize, height: MenuTheme.Metrics.iconChoiceSize)
                .background(
                    isSelected ? MenuTheme.Palette.selectionFill : MenuTheme.Palette.idleFill,
                    in: Circle()
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    HStack(spacing: MenuTheme.Metrics.iconChoiceSpacing) {
        IconChoiceButton(systemImage: "phone.fill", accessibilityLabel: "phone", isSelected: true) {}
        IconChoiceButton(systemImage: "teletype", accessibilityLabel: "teletype", isSelected: false) {}
    }
    .padding()
}
