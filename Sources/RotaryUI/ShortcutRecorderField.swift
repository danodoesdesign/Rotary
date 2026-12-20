import AppKit
import MenuBarUI
import SwiftUI

/// Shows a shortcut and records a new one on click: the next key combination
/// pressed while the menu is open becomes the shortcut. Esc cancels. Adapted
/// from Latte's `ShortcutRecorderField` (its brightness-media-key handling
/// dropped, since Rotary records a plain key shortcut).
struct ShortcutRecorderField: View {
    let title: String
    let shortcut: KeyboardShortcutSpec
    let onChange: (KeyboardShortcutSpec) -> Void
    /// Lets a global monitor stand aside while keys are being recorded. Rotary
    /// has none yet (button capture is a later slice); kept for parity so the
    /// call site does not change when it lands.
    var onRecordingChanged: (Bool) -> Void = { _ in }

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Button(action: toggleRecording) {
                Text(isRecording ? "Press keys…" : shortcut.displayString)
                    .font(.callout)
                    .foregroundStyle(isRecording ? Color.accentColor : Color(nsColor: .labelColor))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(MenuTheme.Palette.label(0.08))
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(isRecording ? Color.accentColor : Color.clear, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(isRecording ? "Recording" : shortcut.displayString)
            .accessibilityHint("Click, then press the new shortcut")
        }
        .onDisappear(perform: stopRecording)
    }

    private func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        isRecording = true
        onRecordingChanged(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if event.keyCode == 53 {  // Esc
                MainActor.assumeIsolated { stopRecording() }
                return nil
            }
            guard let spec = KeyboardShortcutSpec.from(event: event) else { return event }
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
    ShortcutRecorderField(title: "Button shortcut", shortcut: .defaultButtonShortcut) { _ in }
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
