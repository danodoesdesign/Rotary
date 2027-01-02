import struct BarKit.ShortcutTriggerPicker
import MenuBarUI
import RotaryCore
import SwiftUI

/// The body of the "Shortcuts" accordion: which shortcuts the chosen device's
/// button or handle presses, and when.
struct ShortcutsView: View {
    let model: RotaryModel
    /// The one being recorded.
    @State private var recording: ShortcutSlot?

    private var isTing: Bool { model.device == .ting }

    var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.settingSpacing) {
            ShortcutTriggerPicker(hasDevicePicker: model.shelf == .both) {
                if isTing { tingMode } else { popPhoneMode }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.slots, id: \.self) { recorder($0) }
                note(explanation)
            }

            if model.needsPermission { permission }
            if !isTing, let error = model.buttonRuleError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
        .onChange(of: recording) { model.isRecordingShortcut = recording != nil }
        .onDisappear { model.isRecordingShortcut = false }
    }

    private var explanation: String {
        let either = " Use the same shortcut twice, two different ones, or just one."
        // The phone does this by itself, so nothing said into it would arrive.
        let muted = " The phone mutes itself while you hold, so talk into another microphone."
        return switch (model.device, model.popPhoneMode, model.tingMode) {
        case (.popPhone, .turns, _): "The first press starts, the next one stops." + either
        case (.popPhone, .hold, _): "Held for as long as you hold the button." + muted
        case (.popPhone, .press, _): "Each is pressed once." + either + muted
        case (.ting, _, .tap): "Presses the shortcut once when you squeeze."
        case (.ting, _, .hold): "Held for as long as you squeeze."
        case (.ting, _, .press): "Each is pressed once." + either
        }
    }

    private func recorder(_ slot: ShortcutSlot) -> some View {
        ShortcutRecorderField(
            title: slot == .tingHold && model.tingMode == .tap ? "When you squeeze" : slot.title,
            shortcut: model.shortcut(slot),
            isRecording: Binding(
                get: { recording == slot },
                set: { isOn in
                    if isOn { recording = slot } else if recording == slot { recording = nil }
                }),
            onChange: { model.setShortcut($0, for: slot) })
    }

    private var popPhoneMode: some View {
        Picker("When", selection: Binding(get: { model.popPhoneMode }, set: { model.setPopPhoneMode($0) })) {
            Text("Each press").tag(PopPhoneShortcutMode.turns)
            Text("While held").tag(PopPhoneShortcutMode.hold)
            Text("Start and end").tag(PopPhoneShortcutMode.press)
        }
    }

    private var tingMode: some View {
        Picker("When", selection: Binding(get: { model.tingMode }, set: { model.setTingMode($0) })) {
            Text("Press once").tag(TingShortcutMode.tap)
            Text("Hold").tag(TingShortcutMode.hold)
            Text("Start and end").tag(TingShortcutMode.press)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var permission: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Allow key presses")
                note(
                    model.hasAskedForPermission
                        ? "Choose + under the list, then \(model.appName). If it’s in the list already, turn it on."
                        : "macOS wants your OK in System Settings first.")
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Button("Allow…", action: model.askForPermission)
                if model.hasAskedForPermission {
                    Button("Show in Finder", action: model.showAppInFinder)
                }
            }
            .controlSize(.small)
        }
    }
}

#Preview("POP Phone") {
    ShortcutsView(model: .preview(.shortcuts))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Ting, held") {
    ShortcutsView(model: .preview(.tingShortcuts))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Ting, start and end") {
    ShortcutsView(model: .preview(.tingStartAndEnd))
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
