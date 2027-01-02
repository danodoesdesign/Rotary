import AppKit
import struct BarKit.MenuAccordion
import SwiftUI
import Testing
import RotaryCore
@testable import RotaryUI

@MainActor
struct RemoteLayoutTests {
    @Test("Shortcuts and Settings resize without animated intermediate heights")
    func disclosureTransaction() {
        for initial in [false, true] {
            var expanded = initial
            var animated = false
            let source = Binding(get: { expanded }, set: { value, transaction in
                expanded = value
                animated = transaction.animation != nil || !transaction.disablesAnimations
            })
            withAnimation(.easeInOut) {
                MenuContentView.disclosure(source).wrappedValue.toggle()
            }
            #expect(expanded != initial)
            #expect(!animated)
        }
    }

    @Test("Shortcuts and Settings each contribute a stable height to the complete menu")
    func completeMenu() {
        let defaults = emptyDefaults()
        let remote = RemotePanel(watcher: nil, keys: nil, defaults: defaults, voice: RemoteVoice())
        let model = RotaryModel(remote: remote, monitor: nil, defaults: defaults,
            loginItem: FakeLoginItem(), systemAudio: nil, buttonRule: nil, ting: nil,
            keys: nil, buttonHold: nil, radio: nil)
        model.setWiredEnabled(false)
        remote.pretend(true)
        #expect(model.editingRemote)
        func height(_ shortcuts: Bool, _ settings: Bool) -> CGFloat {
            let host = NSHostingView(rootView: MenuContentView(model: model,
                shortcutsInitiallyExpanded: shortcuts, settingsInitiallyExpanded: settings))
            let size = host.fittingSize
            #expect(size.width == 320)
            host.setFrameSize(size)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize == size)
            return size.height
        }
        let closed = height(false, false)
        let shortcuts = height(true, false)
        let settings = height(false, true)
        let both = height(true, true)
        #expect(shortcuts > closed && settings > closed)
        #expect(abs((both - settings) - (shortcuts - closed)) <= 1)
        #expect(height(false, false) == closed)
    }

    @Test("Remote mic modes, status and saved shortcut share the same menu height")
    func micHeight() throws {
        let defaults = emptyDefaults()
        let voice = RemoteVoice()
        voice.approved = true
        voice.registered = true
        voice.profile = true
        let remote = RemotePanel(watcher: nil, keys: nil, defaults: defaults, voice: voice)
        let model = RotaryModel(remote: remote, monitor: nil, defaults: defaults,
            loginItem: FakeLoginItem(), systemAudio: nil, buttonRule: nil, ting: nil,
            keys: nil, buttonHold: nil, radio: nil)
        remote.assign(KeyboardShortcutSpec(keyCode: 49, modifiers: .option), to: .mic)

        remote.assign(KeyboardShortcutSpec(keyCode: 8, modifiers: [.command, .shift]), to: .menu)
        remote.setHold(true, for: .menu)

        func measure(_ name: String, setup: Bool = false, expanded: Bool = false) throws -> CGFloat {
            let host = NSHostingView(rootView: Group {
                if expanded {
                    MenuAccordion(title: "Shortcuts", initiallyExpanded: true) {
                        RemoteShortcuts(model: model, remote: remote)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 10)
                } else if setup {
                    RemoteMicSetup(voice: voice, enabled: remote.useRemoteMic)
                } else {
                    RemoteShortcuts(model: model, remote: remote)
                }
            }.frame(width: expanded ? 320 : 308).background(Color(nsColor: .windowBackgroundColor)))
            let size = host.fittingSize
            #expect(size.width == (expanded ? 320 : 308))
            if let folder = ProcessInfo.processInfo.environment["ROTARY_MENU_PICTURES"] {
                let frame = CGRect(origin: .zero, size: size)
                let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                window.setFrameOrigin(.init(x: -20000, y: -20000))
                host.layoutSubtreeIfNeeded()
                let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: image)
                try image.representation(using: .png, properties: [:])?.write(to:
                    URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
                window.close()
            }
            return size.height
        }
        let base = try measure("shortcut")
        let reviewHeight = try measure("review-shortcut", expanded: true)
        remote.setRemoteMic(true)
        #expect(try measure("preparing") == base)
        voice.receive(.ready)
        #expect(try measure("mic-only") == base)
        #expect(!voice.hasSystemInput)
        voice.receive(.driverReady)
        #expect(voice.hasSystemInput)
        #expect(try measure("system-input") == base)
        #expect(try measure("review-mic", expanded: true) == reviewHeight)
        #expect(!voice.switchInputWhileHeld)
        remote.setSwitchInputWhileHeld(true)
        #expect(try measure("switch-while-held") == base)
        let restored = RemotePanel(watcher: nil, keys: nil, defaults: defaults, voice: RemoteVoice())
        #expect(restored.micHold == nil && restored.useRemoteMic)
        #expect(restored.voice?.switchInputWhileHeld == true)
        remote.assignMicHold(KeyboardShortcutSpec(keyCode: nil, modifiers: .function))
        voice.receive(.driverReady)
        remote.setSwitchInputWhileHeld(false)
        #expect(try measure("held-shortcut") == base)
        remote.setSwitchInputWhileHeld(true)
        #expect(try measure("review-hold", expanded: true) == reviewHeight)
        voice.message = "Remote mic active"
        #expect(try measure("active") == base)
        voice.message = "No complete remote audio. Check the Bluetooth profile."
        #expect(try measure("error") == base)
        voice.receive(.deviceLost)
        #expect(try measure("device-lost") == base)
        voice.receive(.driverReady)
        _ = try measure("setup", setup: true)
        voice.approved = false
        voice.profile = false
        _ = try measure("missing-setup", setup: true)
        #expect(try measure("missing") == base)
        voice.approved = true
        voice.profile = true
        remote.assign(KeyboardShortcutSpec(keyCode: 117, modifiers: [.control, .option, .shift, .command]), to: .quieter)
        remote.assignMicHold(remote.shortcuts[.quieter])
        let expanded = try measure("long-key")
        #expect(expanded > base)
        remote.assignMicHold(nil)
        #expect(try measure("long-key-mic") == expanded)
    }
}
