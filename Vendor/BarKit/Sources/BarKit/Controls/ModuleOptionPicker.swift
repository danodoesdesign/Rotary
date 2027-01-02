import SwiftUI

/// A row of `ModuleOptionButton`s for a module tray, one per option, with
/// the current one selected. Choosing an option reports it; the host decides
/// whether the tray stays open.
public struct ModuleOptionPicker<Option: Hashable & Identifiable>: View {
    private let options: [Option]
    private let selection: Option?
    private let title: (Option) -> String
    private let systemImage: (Option) -> String
    private let iconRotation: (Option) -> Angle
    private let accessibilityLabel: (Option) -> String?
    private let onSelect: (Option) -> Void

    public init(
        options: [Option],
        selection: Option?,
        title: @escaping (Option) -> String,
        systemImage: @escaping (Option) -> String,
        iconRotation: @escaping (Option) -> Angle = { _ in .zero },
        accessibilityLabel: @escaping (Option) -> String? = { _ in nil },
        onSelect: @escaping (Option) -> Void
    ) {
        self.options = options
        self.selection = selection
        self.title = title
        self.systemImage = systemImage
        self.iconRotation = iconRotation
        self.accessibilityLabel = accessibilityLabel
        self.onSelect = onSelect
    }

    public var body: some View {
        HStack(alignment: .top, spacing: MenuTheme.Metrics.moduleSpacing) {
            ForEach(options) { option in
                ModuleOptionButton(
                    title: title(option),
                    systemImage: systemImage(option),
                    iconRotation: iconRotation(option),
                    accessibilityLabel: accessibilityLabel(option),
                    isSelected: option == selection
                ) {
                    onSelect(option)
                }
            }
        }
    }
}

#Preview {
    enum Rotation: Int, CaseIterable, Identifiable {
        case degrees0 = 0
        case degrees90 = 90
        case degrees180 = 180
        case degrees270 = 270

        var id: Self { self }
    }
    struct Demo: View {
        @State private var rotation = Rotation.degrees90

        var body: some View {
            GlassPanel {
                ModuleOptionPicker(
                    options: Rotation.allCases,
                    selection: rotation,
                    title: { "\($0.rawValue)°" },
                    systemImage: { _ in "display" },
                    iconRotation: { .degrees(Double($0.rawValue)) },
                    accessibilityLabel: { "Rotate \($0.rawValue) degrees" },
                    onSelect: { rotation = $0 }
                )
            }
        }
    }
    return Demo()
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
