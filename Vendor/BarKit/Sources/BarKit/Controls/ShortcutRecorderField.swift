import AppKit
import SwiftUI

/// Shows a shortcut and records a new one on click: the next key combination
/// pressed while the menu is open becomes the shortcut, including any media
/// key in `allowedMediaKeys`. Esc cancels.
public struct ShortcutRecorderField: View {
    private let title: String
    private let shortcut: KeyboardShortcutSpec
    private let allowedMediaKeys: Set<MediaKey>
    private let onChange: (KeyboardShortcutSpec) -> Void
    /// Lets a global monitor stand aside while keys are being recorded.
    private let onRecordingChanged: (Bool) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    /// - Parameter allowedMediaKeys: The media keys the field accepts. None
    ///   by default, so a host cannot be made to swallow Play or Mute
    ///   system-wide by recording them for something unrelated.
    public init(
        title: String,
        shortcut: KeyboardShortcutSpec,
        allowedMediaKeys: Set<MediaKey> = [],
        onChange: @escaping (KeyboardShortcutSpec) -> Void,
        onRecordingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.title = title
        self.shortcut = shortcut
        self.allowedMediaKeys = allowedMediaKeys
        self.onChange = onChange
        self.onRecordingChanged = onRecordingChanged
    }

    public var body: some View {
        HStack {
            Text(verbatim: title)
            Spacer(minLength: MenuTheme.Metrics.rowControlSpacing)
            Button(action: toggleRecording) {
                Text(verbatim: isRecording ? "Press keys…" : shortcut.displayString)
                    .font(MenuTheme.Typography.shortcutField)
                    .foregroundStyle(isRecording ? Color.accentColor : Color(nsColor: .labelColor))
                    .padding(.horizontal, MenuTheme.Metrics.fieldHorizontalPadding)
                    .padding(.vertical, MenuTheme.Metrics.fieldVerticalPadding)
                    .background(
                        RoundedRectangle(cornerRadius: MenuTheme.Metrics.fieldCornerRadius)
                            .fill(MenuTheme.Palette.fieldFill)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: MenuTheme.Metrics.fieldCornerRadius)
                            .strokeBorder(
                                isRecording ? Color.accentColor : Color.clear,
                                lineWidth: MenuTheme.Metrics.fieldBorderWidth)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isRecording ? "Recording" : shortcut.displayString)
            .accessibilityHint(Text(verbatim: "Click, then press the new shortcut"))
        }
        .onDisappear(perform: stopRecording)
    }

    private func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        isRecording = true
        onRecordingChanged(true)
        let allowedMediaKeys = allowedMediaKeys
        let events: NSEvent.EventTypeMask = allowedMediaKeys.isEmpty ? [.keyDown] : [.keyDown, .systemDefined]
        monitor = NSEvent.addLocalMonitorForEvents(matching: events) { event in
            if event.type == .keyDown, event.keyCode == KeyboardShortcutSpec.escapeKeyCode {
                MainActor.assumeIsolated { stopRecording() }
                return nil
            }
            guard let spec = KeyboardShortcutSpec.from(event: event, allowedMediaKeys: allowedMediaKeys) else {
                return event
            }
            MainActor.assumeIsolated {
                onChange(spec)
                stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        if isRecording {
            onRecordingChanged(false)
        }
        isRecording = false
    }
}

#Preview {
    @Previewable @State var shortcut = KeyboardShortcutSpec(keyCode: 35, modifiers: [.command, .option])
    VStack(spacing: MenuTheme.Metrics.settingSpacing) {
        ShortcutRecorderField(title: "Shortcut", shortcut: shortcut) { shortcut = $0 }
        ShortcutRecorderField(
            title: "Brighter",
            shortcut: KeyboardShortcutSpec(key: .mediaKey(.brightnessUp), modifiers: [.command, .option]),
            allowedMediaKeys: [.brightnessUp, .brightnessDown]
        ) { _ in }
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
