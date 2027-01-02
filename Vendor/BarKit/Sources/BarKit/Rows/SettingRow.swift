import SwiftUI

/// A setting with its title and description stacked on the left and a small
/// switch centred against them on the right. The whole label toggles it.
public struct SettingRow: View {
    let title: Text
    var description: String?
    @Binding var isOn: Bool

    public init(title: String, description: String? = nil, isOn: Binding<Bool>) {
        self.title = Text(verbatim: title)
        self.description = description
        _isOn = isOn
    }

    /// For titles that carry more than plain text, such as an inline symbol:
    /// `Text("Match \(Image(systemName: "apple.logo")) brightness")`. That
    /// interpolation is the one `Text` form that can carry an image, and there
    /// is no verbatim spelling of it; with no string tables in the kit or the
    /// app, the key falls back to its own text.
    public init(title: Text, description: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.description = description
        _isOn = isOn
    }

    public var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.labelSpacing) {
                title
                if let description {
                    Text(description)
                        .font(MenuTheme.Typography.description)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
    }
}

#Preview {
    @Previewable @State var isOn = true
    VStack(spacing: MenuTheme.Metrics.settingSpacing) {
        SettingRow(title: "Launch at login", isOn: $isOn)
        SettingRow(
            title: "Capture the play/pause button",
            description: "The button is swallowed so it never reaches the foreground app.",
            isOn: $isOn
        )
        SettingRow(
            // Inline symbols need `Text`'s interpolation; see `init(title:description:isOn:)`.
            title: Text("Match \(Image(systemName: "apple.logo")) brightness"),
            description: "Follows the Mac's brightness.",
            isOn: $isOn
        )
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
