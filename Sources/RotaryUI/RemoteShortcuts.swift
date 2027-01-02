import BarKit
import RotaryCore
import SwiftUI

struct RemoteShortcuts: View {
    let model: RotaryModel
    let remote: RemotePanel
    @State private var recording: RemoteButton?
    @State private var showingSetup = false
    @State private var showingHelp = false

    private var microphone: RemoteVoice? {
        remote.isPretending ? nil : remote.voice as? RemoteVoice
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let voice = microphone {
                micButton(voice)
                Divider()
            }
            buttonList
            if remote.problem == .control {
                note("Close other remote apps, then choose Refresh to try again.")
            }
            if remote.hasUsableShortcut && !model.canPressKeys {
                Button("Allow key presses…", action: model.askForPermission)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, MenuTheme.Metrics.rowHorizontalPadding)
        .onChange(of: recording) { model.isRecordingShortcut = recording != nil }
        .onDisappear { model.isRecordingShortcut = false }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(MenuTheme.Typography.moduleTitle).accessibilityAddTraits(.isHeader)
    }

    private var buttonList: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                heading(microphone == nil ? "Buttons" : "Other buttons")
                Button("How button shortcuts work", systemImage: "info.circle") { showingHelp.toggle() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("How button shortcuts work")
                    .popover(isPresented: $showingHelp) {
                        VStack(alignment: .leading, spacing: 8) {
                            heading("Button shortcuts")
                            note("Click Record and press a shortcut, or use the arrow to choose a key.")
                            note("Press sends the shortcut on release. Hold keeps it down until you let go.")
                            note("Shortcuts replace Mac controls. Other buttons may go silent.")
                        }
                        .frame(width: 236)
                        .padding()
                    }
            }
            ForEach(RemoteButton.allCases.filter { $0 != .mic || microphone == nil }) { button in
                editor(button)
            }
        }
    }

    private func editor(_ button: RemoteButton) -> some View {
        RemoteAssignmentLayout {
            recorder(button)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if remote.shortcuts[button] != nil && !remote.unavailable(button) {
                Picker("\(button.name) action", selection: Binding(
                    get: { remote.holdButtons.contains(button) },
                    set: { remote.setHold($0, for: button) }
                )) {
                    Text("Press").tag(false)
                    Text("Hold").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .fixedSize()
                .help("Press sends the shortcut on release. Hold keeps it down until you let go.")
                .disabled(recording != nil)
            }
        }
    }

    private func recorder(_ button: RemoteButton, whileTalking: Bool = false) -> some View {
        let assign: (KeyboardShortcutSpec?) -> Void = { shortcut in
            if whileTalking { remote.assignMicHold(shortcut) }
            else { remote.assign(shortcut, to: button) }
        }
        let title = button == .mic && microphone != nil ? "Shortcut" : button.name
        let heldTitle = (remote.micHold?.displayString.count ?? 0) > 10 ? "While held" : "Shortcut while held"
        return ShortcutRecorderField(
            title: whileTalking ? heldTitle : title,
            shortcut: whileTalking ? remote.micHold : remote.shortcuts[button], allowsPlainKey: true,
            unavailable: remote.unavailable(button) ? "macOS doesn’t report this button." : nil,
            isRecording: Binding(
                get: { recording == button },
                set: { active in
                    if active { recording = button } else if recording == button { recording = nil }
                }),
            onChange: assign
        ) {
            ForEach(RemoteKeyGroup.groups, id: \.name) { group in
                Menu(group.name) {
                    ForEach(group.keys, id: \.code) { key in
                        Button {
                            recording = nil
                            assign(KeyboardShortcutSpec(keyCode: key.code, modifiers: []))
                        } label: {
                            Text(verbatim: key.name)
                        }
                    }
                }
            }
        }
    }

    private func micButton(_ voice: RemoteVoice) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                heading("Mic button")
                Spacer()
                if voice.isStreaming {
                    Button("Stop microphone", action: remote.stopMicrophone)
                        .controlSize(.small)
                } else {
                    Button(voice.approved && voice.profile ? "Setup & privacy…" : "Set up microphone…") {
                        showingSetup.toggle()
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                    .popover(isPresented: $showingSetup) {
                        RemoteMicSetup(voice: voice, enabled: remote.useRemoteMic)
                    }
                }
            }
            .frame(minHeight: 20)

            SettingRow(title: "Use remote microphone", isOn: Binding(
                get: { remote.useRemoteMic },
                set: { enabled in
                    guard !enabled || (voice.approved && voice.profile)
                    else { showingSetup = true; return }
                    remote.setRemoteMic(enabled)
                }
            ))
            .disabled(recording != nil || voice.isStreaming)

            if remote.useRemoteMic {
                recorder(.mic, whileTalking: true)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minHeight: 24)
                    .disabled(voice.isStreaming)
                    .help("Leave this empty to use just the microphone.")
                SettingRow(title: "Switch system microphone while held", isOn: Binding(
                    get: { voice.switchInputWhileHeld }, set: remote.setSwitchInputWhileHeld
                ))
                .frame(minHeight: 24)
                .disabled(recording != nil || voice.isStreaming || !voice.inputReady || !voice.hasSystemInput)
                .help("Apps using System Default return to your previous mic when you let go.")
                note(micStatus(voice)).frame(minHeight: 26, alignment: .leading)
            } else {
                editor(.mic).frame(minHeight: 24)
                note("Press taps once. Hold keeps the keys down.")
                    .frame(minHeight: 24, alignment: .leading)
                note(voice.message.isEmpty
                    ? "The remote mic uses PacketLogger, which can see all Bluetooth traffic on this Mac."
                    : voice.message)
                    .frame(minHeight: 26, alignment: .leading)
            }
        }
        .onAppear { if RemoteVoice.packaged { voice.refresh() } }
    }

    private func micStatus(_ voice: RemoteVoice) -> String {
        if let issue = voice.routingIssue { return issue }
        if !voice.message.isEmpty { return voice.message }
        if !voice.approved { return "Open microphone setup to enable Rotary’s helper." }
        if !voice.profile { return "Apple’s Bluetooth logging profile is missing or expired. Check microphone setup." }
        if !voice.inputReady { return "Preparing the remote microphone…" }
        if voice.hasSystemInput && voice.switchInputWhileHeld {
            return "Apps using System Default switch to the remote while you hold. Release to switch back."
        }
        return "Choose Rotary — Siri Remote in your app’s mic menu. Release the button to mute."
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(MenuTheme.Typography.description).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// Keep a single recorder mounted as its contents change. A second copy
// could install another keyboard monitor while recording.
private struct RemoteAssignmentLayout: Layout {
    private let gap: CGFloat = 6

    private func fits(_ views: Subviews, width: CGFloat) -> Bool {
        views.count == 1 || views[0].sizeThatFits(.unspecified).width + gap
            + views[1].sizeThatFits(.unspecified).width <= width
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let available = MenuTheme.Metrics.width - 2 * MenuTheme.Metrics.contentInset
        let width = min(proposal.width ?? available, available)
        let field = subviews[0].sizeThatFits(.init(width: width, height: nil))
        let action = subviews.count == 2 ? subviews[1].sizeThatFits(.unspecified) : .zero
        let height = fits(subviews, width: width)
            ? max(field.height, action.height)
            : field.height + gap + action.height
        return CGSize(width: width, height: max(22, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var width = bounds.width
        let inline = fits(subviews, width: width)
        if subviews.count == 2 {
            let size = subviews[1].sizeThatFits(.unspecified)
            if inline { width -= size.width + gap }
            subviews[1].place(at: .init(x: bounds.maxX, y: inline ? bounds.midY : bounds.maxY),
                              anchor: inline ? .trailing : .bottomTrailing, proposal: .unspecified)
        }
        subviews[0].place(at: .init(x: bounds.minX, y: inline ? bounds.midY : bounds.minY),
                          anchor: inline ? .leading : .topLeading, proposal: .init(width: width, height: nil))
    }
}

struct RemoteMicSetup: View {
    let voice: RemoteVoice
    let enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Microphone setup").font(.headline)
            status("Rotary helper", ready: voice.approved)
            status("Bluetooth logging profile", ready: voice.profile)
            if !voice.approved {
                Button(voice.registered ? "Approve in System Settings…" : "Set up microphone helper…") {
                    voice.setup()
                }
            }
            if !voice.profile {
                Text("Apple’s profile expires after three days. Install it again, then check setup.")
                    .font(.callout)
            }
            Divider()
            Text("PacketLogger sees Mac-wide Bluetooth traffic while the mic is on. Apple’s profile can keep diagnostic logs.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Button("Check setup") { voice.refresh() }
                if voice.registered && voice.approved && !enabled {
                    Spacer()
                    Button("Remove helper", role: .destructive) { voice.remove() }
                }
            }
            .controlSize(.small)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 248)
        .padding()
    }

    private func status(_ title: String, ready: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ready ? Color.green : Color.orange)
                .accessibilityLabel(ready ? "Ready" : "Needs setup")
        }
    }
}
