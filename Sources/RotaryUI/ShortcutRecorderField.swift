import AppKit
import struct BarKit.ShortcutAssignmentRow
import MenuBarUI
import SwiftUI

/// Shows a shortcut and records a new one on click: the next key combination
/// pressed while the menu is open becomes the shortcut, as do modifiers pressed
/// and let go on their own. Esc cancels. Adapted from Latte's
/// `ShortcutRecorderField`, without its brightness keys and with a way to have
/// none.
struct ShortcutRecorderField<Choices: View>: View {
    let title: String
    let shortcut: KeyboardShortcutSpec?
    let allowsPlainKey: Bool
    let unavailable: String?
    let choices: Choices
    /// Only one field can record at a time, so whoever shows them keeps track.
    @Binding var isRecording: Bool
    /// `nil` when it is cleared.
    let onChange: (KeyboardShortcutSpec?) -> Void

    @State private var monitor: Any?
    /// Every modifier held since they were last all up.
    @State private var held: NSEvent.ModifierFlags = []

    init(
        title: String, shortcut: KeyboardShortcutSpec?, allowsPlainKey: Bool = false, unavailable: String? = nil,
        isRecording: Binding<Bool>, onChange: @escaping (KeyboardShortcutSpec?) -> Void,
        @ViewBuilder choices: () -> Choices = { EmptyView() }
    ) {
        self.title = title
        self.shortcut = shortcut
        self.allowsPlainKey = allowsPlainKey
        self.unavailable = unavailable
        _isRecording = isRecording
        self.onChange = onChange
        self.choices = choices()
    }

    var body: some View {
        ShortcutAssignmentRow(
            title, value: shortcut?.displayString, unavailable: unavailable,
            isRecording: $isRecording, clear: { onChange(nil) }
        ) {
            choices
        }
        .onChange(of: isRecording) { isRecording ? startListening() : stopListening() }
        .onDisappear {
            stopListening()
            isRecording = false
        }
    }

    private func startListening() {
        stopListening()
        held = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if event.type == .flagsChanged {
                let now = event.modifierFlags.intersection([.control, .option, .shift, .command, .function])
                MainActor.assumeIsolated {
                    if !now.isEmpty {
                        held.formUnion(now)
                    } else if held != .shift, let spec = KeyboardShortcutSpec(keyCode: nil, modifiers: held) {
                        onChange(spec)
                        stopRecording()
                    } else {
                        held = []
                    }
                }
                return event
            }
            if event.keyCode == 53 {  // Esc
                MainActor.assumeIsolated { stopRecording() }
                return nil
            }
            let captured = allowsPlainKey && RemoteKeyGroup.names[event.keyCode] != nil
                ? KeyboardShortcutSpec(keyCode: event.keyCode, modifiers: event.modifierFlags)
                : KeyboardShortcutSpec.from(event: event)
            guard let spec = captured else { return event }
            MainActor.assumeIsolated {
                onChange(spec)
                stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        stopListening()
        isRecording = false
    }

    private func stopListening() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }
}

#Preview {
    @Previewable @State var isRecording = false
    ShortcutRecorderField(
        title: "Press to start", shortcut: .defaultButtonShortcut, isRecording: $isRecording, onChange: { _ in })
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
