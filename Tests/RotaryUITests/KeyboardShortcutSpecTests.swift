import AppKit
import RotaryCore
import Testing

@testable import RotaryUI

@Suite("Keyboard shortcut specs")
struct KeyboardShortcutSpecTests {
    @Test("Specs encode and decode, keeping only real modifiers")
    func encoding() {
        let spec = KeyboardShortcutSpec(keyCode: 35, modifiers: [.command, .option, .numericPad])
        #expect(spec.modifiers == [.command, .option])
        #expect(KeyboardShortcutSpec(encoded: spec.encoded) == spec)
        #expect(
            KeyboardShortcutSpec(encoded: KeyboardShortcutSpec.defaultButtonShortcut.encoded)
                == .defaultButtonShortcut)
        #expect(KeyboardShortcutSpec(encoded: "garbage") == nil)
        #expect(KeyboardShortcutSpec(encoded: "0:x9") == nil)
    }

    @Test("Modifiers alone are a shortcut too")
    func modifiersAlone() throws {
        let spec = try #require(KeyboardShortcutSpec(keyCode: nil, modifiers: [.control, .option]))
        #expect(spec.displayString == "⌃⌥")
        #expect(KeyboardShortcutSpec(encoded: spec.encoded) == spec)
        #expect(spec.karabinerEvent == .key(code: "left_option", modifiers: ["left_control"]))
        #expect(spec.chord == KeyChord(flags: [.maskControl, .maskAlternate], key: nil))
        let fn = try #require(KeyboardShortcutSpec(keyCode: nil, modifiers: .function))
        #expect(fn.displayString == "fn")
        #expect(fn.karabinerEvent == .key(code: "fn", modifiers: []))
        #expect(KeyboardShortcutSpec(keyCode: nil, modifiers: []) == nil)
    }

    @Test("Shortcuts translate to Karabiner key codes and modifier names")
    func karabinerEvents() {
        #expect(
            KeyboardShortcutSpec.defaultButtonShortcut.karabinerEvent
                == .key(code: "p", modifiers: ["left_option", "left_command"]))
        #expect(KeyboardShortcutSpec(keyCode: 97, modifiers: []).karabinerEvent == .key(code: "f6", modifiers: []))
        #expect(
            KeyboardShortcutSpec(keyCode: 49, modifiers: [.control]).karabinerEvent
                == .key(code: "spacebar", modifiers: ["left_control"]))
    }

    @Test("The default button shortcut reads as ⌥⌘P")
    func defaultDisplayString() {
        #expect(KeyboardShortcutSpec.defaultButtonShortcut.displayString == "⌥⌘P")
    }

    @Test("Matching ignores device-dependent flag bits and respects the key")
    func matching() {
        let p = KeyboardShortcutSpec(keyCode: 35, modifiers: [.command, .option])
        let pressed: NSEvent.ModifierFlags = [.command, .option, NSEvent.ModifierFlags(rawValue: 0x100)]
        #expect(p.matches(keyCode: 35, modifiers: pressed))
        #expect(!p.matches(keyCode: 8, modifiers: pressed))
        #expect(!p.matches(keyCode: 35, modifiers: [.command]))
    }

    @Test("The recorder refuses a bare letter but accepts a chord")
    func recorderEvents() throws {
        let bare = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
            ))
        #expect(KeyboardShortcutSpec.from(event: bare) == nil)

        let chord = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
                context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
            ))
        #expect(KeyboardShortcutSpec.from(event: chord)?.displayString == "⇧⌘A")
    }

    @Test("A function key may stand alone")
    func functionKeyStandsAlone() throws {
        let f5 = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.function], timestamp: 0, windowNumber: 0,
                context: nil, characters: "\u{F705}", charactersIgnoringModifiers: "\u{F705}", isARepeat: false,
                keyCode: 96
            ))
        #expect(KeyboardShortcutSpec.from(event: f5) == KeyboardShortcutSpec(keyCode: 96, modifiers: []))
    }
}
