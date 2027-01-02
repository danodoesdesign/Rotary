import SwiftUI

/// Presentation for an optional binding. The host owns key capture, which
/// keys are valid and whether the device can report this particular button.
public struct ShortcutAssignmentRow<Choices: View>: View {
    private let title: String
    private let value: String?
    private let unavailable: String?
    @Binding private var isRecording: Bool
    private let clear: () -> Void
    private let choices: Choices

    public init(
        _ title: String, value: String?, unavailable: String? = nil,
        isRecording: Binding<Bool>, clear: @escaping () -> Void,
        @ViewBuilder choices: () -> Choices = { EmptyView() }
    ) {
        self.title = title
        self.value = value
        self.unavailable = unavailable
        _isRecording = isRecording
        self.clear = clear
        self.choices = choices()
    }

    public var body: some View {
        HStack(spacing: MenuTheme.Metrics.fieldSpacing) {
            Text(verbatim: title)
            if let unavailable {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .help(unavailable)
                    .accessibilityLabel(Text(verbatim: unavailable))
            }
            Spacer(minLength: MenuTheme.Metrics.rowControlSpacing)
            if value != nil, !isRecording {
                Button("Clear", systemImage: "xmark.circle.fill", action: clear)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear \(title)")
                    .accessibilityLabel("Clear \(title)")
            }
            Button { isRecording.toggle() } label: {
                Text(verbatim: isRecording ? "Press keys…" : value ?? "Record…")
                    .font(MenuTheme.Typography.shortcutField)
                    .foregroundStyle(
                        isRecording ? Color.accentColor : Color(nsColor: value == nil ? .secondaryLabelColor : .labelColor)
                    )
                    .padding(.horizontal, MenuTheme.Metrics.fieldHorizontalPadding)
                    .padding(.vertical, MenuTheme.Metrics.fieldVerticalPadding)
                    .background(MenuTheme.Palette.fieldFill, in: .rect(cornerRadius: MenuTheme.Metrics.fieldCornerRadius))
                    .overlay {
                        RoundedRectangle(cornerRadius: MenuTheme.Metrics.fieldCornerRadius)
                            .strokeBorder(
                                isRecording ? Color.accentColor : Color.clear,
                                lineWidth: MenuTheme.Metrics.fieldBorderWidth)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: isRecording ? "Recording" : value ?? "None"))
            .accessibilityHint("Click, then press the new shortcut")
            if Choices.self != EmptyView.self {
                Menu {
                    choices
                } label: {
                    Image(systemName: "chevron.down").frame(width: 18, height: 20)
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .help("Choose a key for \(title)")
                .accessibilityLabel("Choose a key for \(title)")
            }
        }
    }
}

/// Select a shortcut editor only when both devices are present.
public struct DeviceShortcutPicker: View {
    private let primary: String
    private let secondary: String
    @Binding private var editingSecondary: Bool

    public init(primary: String, secondary: String, editingSecondary: Binding<Bool>) {
        self.primary = primary
        self.secondary = secondary
        _editingSecondary = editingSecondary
    }

    public var body: some View {
        HStack {
            Text("Device")
            Spacer(minLength: MenuTheme.Metrics.rowControlSpacing)
            Picker("Shortcuts for", selection: $editingSecondary) {
                Text(verbatim: primary).tag(false)
                Text(verbatim: secondary).tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
        }
    }
}

/// When a device selector already occupies the segmented row, show the
/// trigger as a labelled pop-up instead of stacking two segmented controls.
public struct ShortcutTriggerPicker<Choices: View>: View {
    private let hasDevicePicker: Bool
    private let choices: Choices

    public init(hasDevicePicker: Bool, @ViewBuilder choices: () -> Choices) {
        self.hasDevicePicker = hasDevicePicker
        self.choices = choices()
    }

    public var body: some View {
        if hasDevicePicker {
            HStack {
                Text("Trigger")
                Spacer(minLength: MenuTheme.Metrics.rowControlSpacing)
                choices.pickerStyle(.menu).labelsHidden().fixedSize()
            }
        } else {
            choices.pickerStyle(.segmented).labelsHidden()
        }
    }
}
