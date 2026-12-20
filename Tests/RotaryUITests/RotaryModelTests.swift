import Foundation
import MenuBarUI
import RotaryCore
import Testing

@testable import RotaryUI

@MainActor
@Suite("Rotary model settings")
struct RotaryModelTests {
    @Test("The menu-bar symbol defaults to the handset and drives statusSymbol")
    func defaultSymbol() {
        let (model, _) = makeModel()
        #expect(model.statusSymbol == .name("phone.fill"))
    }

    @Test("Choosing a preset symbol updates statusSymbol and persists it")
    func choosingASymbolPersists() {
        let (model, defaults) = makeModel()
        #expect(model.setMenuBarSymbol(from: "teletype"))
        #expect(model.statusSymbol == .name("teletype"))
        #expect(defaults.string(forKey: "menuBarSymbolName") == "teletype")

        // A fresh model reads the stored choice back.
        let reread = RotaryModel(monitor: nil, defaults: defaults, loginItem: FakeLoginItem())
        #expect(reread.statusSymbol == .name("teletype"))
    }

    @Test("An unknown symbol is rejected and leaves the choice unchanged")
    func rejectsUnknownSymbol() {
        let (model, _) = makeModel()
        #expect(!model.setMenuBarSymbol(from: "not.a.real.symbol"))
        #expect(model.statusSymbol == .name("phone.fill"))
    }

    @Test("Every advertised preset is a real SF Symbol")
    func presetsAreValid() {
        for preset in RotaryModel.presetMenuBarSymbols {
            #expect(MenuBarSymbol(userInput: preset) == .name(preset), "\(preset) is not a valid SF Symbol")
        }
    }

    @Test("Show-only-while-connected gates menu-bar visibility and persists")
    func showOnlyWhileConnectedGatesVisibility() {
        let (model, defaults) = makeModel()
        #expect(model.isMenuBarItemVisible)  // default: always visible

        model.setShowOnlyWhileConnected(true)
        #expect(defaults.bool(forKey: "showOnlyWhileConnected"))
        #expect(model.isMenuBarItemVisible)  // turned on while disconnected → kept until the next disconnect

        model.setConnected(true)
        #expect(model.isMenuBarItemVisible)  // connected → shown

        model.setConnected(false)
        #expect(!model.isMenuBarItemVisible)  // disconnected + gated → hidden
    }

    @Test("Launch at login reflects the login item after a successful toggle")
    func launchAtLoginReflectsService() {
        let (model, _) = makeModel(loginItem: FakeLoginItem())
        #expect(!model.launchAtLoginEnabled)
        model.setLaunchAtLoginEnabled(true)
        #expect(model.launchAtLoginEnabled)
        model.setLaunchAtLoginEnabled(false)
        #expect(!model.launchAtLoginEnabled)
    }

    @Test("A failed registration snaps the switch back to the real state")
    func failedLoginRegistrationSnapsBack() {
        let (model, _) = makeModel(loginItem: FailingLoginItem())
        model.setLaunchAtLoginEnabled(true)
        #expect(!model.launchAtLoginEnabled)
    }

    @Test("A connection has a stock shortcut, stored per connection")
    func shortcutsPersistPerConnection() {
        let (model, defaults) = makeModel()
        #expect(model.shortcut(for: .wisprFlow).displayString == "⌥⌘P")

        let f6 = KeyboardShortcutSpec(keyCode: 97, modifiers: [.control])
        model.setShortcut(f6, for: .wisprFlow)
        #expect(defaults.string(forKey: "shortcut.wisprFlow") == f6.encoded)
        #expect(reopen(defaults).shortcut(for: .wisprFlow) == f6)
    }

    @Test("The old single button shortcut migrates to Wispr Flow's")
    func legacyShortcutMigrates() {
        let (_, defaults) = makeModel()
        let f6 = KeyboardShortcutSpec(keyCode: 97, modifiers: [.control])
        defaults.set(f6.encoded, forKey: "buttonShortcut")
        #expect(reopen(defaults).shortcut(for: .wisprFlow) == f6)
    }

    @Test("Wispr Flow is on by default; switching it off is remembered and rests the mic-swap")
    func connectionOnOff() {
        let (model, defaults) = makeModel()
        #expect(model.activeConnection == .wisprFlow)
        #expect(model.isConnectionEnabled(.wisprFlow))
        #expect(model.connectionStatusText(.wisprFlow) == "Button starts dictation on the handset")

        model.setConnection(.wisprFlow, enabled: false)
        #expect(model.activeConnection == nil)
        #expect(model.micSwapStatus == .off)
        #expect(model.connectionStatusText(.wisprFlow) == "Off")
        #expect(defaults.string(forKey: "activeConnection") == "")
        #expect(reopen(defaults).activeConnection == nil)

        model.setConnection(.wisprFlow, enabled: true)
        #expect(model.activeConnection == .wisprFlow)
        #expect(model.micSwapStatus == .ready)
        #expect(reopen(defaults).activeConnection == .wisprFlow)
    }

    @Test("The earlier multi-switch preference migrates to a single choice")
    func legacyEnabledSetMigrates() {
        let (_, defaults) = makeModel()
        defaults.set("wisprFlow", forKey: "enabledConnections")
        #expect(reopen(defaults).activeConnection == .wisprFlow)
        defaults.set("", forKey: "enabledConnections")
        #expect(reopen(defaults).activeConnection == nil)
    }

    @Test("A Wispr Flow switch turned off before Connections existed stays off")
    func legacyWisprFlowOffMigrates() {
        let (_, defaults) = makeModel()
        defaults.set(false, forKey: "wisprFlowEnabled")
        #expect(reopen(defaults).enabledConnections.isEmpty)
    }

    @Test("Reopening the app shows a hidden item until the handset next disconnects")
    func revealWhileDisconnected() {
        let (model, _) = makeModel()
        model.setShowOnlyWhileConnected(true)
        model.setConnected(false)
        // Turning the setting on while disconnected also reveals; clear that
        // first so the test exercises the reopen path on its own.
        model.setConnected(true)
        model.setConnected(false)
        #expect(!model.isMenuBarItemVisible)

        model.revealMenuBarItem()
        #expect(model.isMenuBarItemVisible)

        model.setConnected(true)
        #expect(model.isMenuBarItemVisible)
        #expect(!model.isRevealedWhileDisconnected, "a connection spends the reveal")

        model.setConnected(false)
        #expect(!model.isMenuBarItemVisible, "hidden again once the handset has gone")
    }

    @Test("Turning the setting on while disconnected keeps the item until the handset next disconnects")
    func hidingWhileDisconnectedDoesNotVanish() {
        let (model, _) = makeModel()
        model.setConnected(false)
        model.setShowOnlyWhileConnected(true)
        #expect(model.isMenuBarItemVisible)
        #expect(model.isRevealedWhileDisconnected)

        model.setShowOnlyWhileConnected(false)
        #expect(model.isMenuBarItemVisible)
        #expect(!model.isRevealedWhileDisconnected)
    }

    @Test("Reopening is a no-op while connected or while the setting is off")
    func revealIsANoOpOtherwise() {
        let (model, _) = makeModel()
        model.setConnected(true)
        model.setShowOnlyWhileConnected(true)
        model.revealMenuBarItem()
        #expect(!model.isRevealedWhileDisconnected)

        model.setShowOnlyWhileConnected(false)
        model.setConnected(false)
        model.revealMenuBarItem()
        #expect(!model.isRevealedWhileDisconnected)
        #expect(model.isMenuBarItemVisible)
    }

    @Test("Preferences carry over from the Popover bundle identifier, once, without overwriting")
    func legacyMigration() {
        let suite = "RotaryUITests.migrate.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let legacy: [String: Any] = ["activeConnection": "wisprFlow", "showWaveform": false, "unrelated": 1]
        #expect(Preferences.migrate(from: legacy, into: defaults))
        #expect(defaults.string(forKey: "activeConnection") == "wisprFlow")
        #expect(defaults.object(forKey: "unrelated") == nil, "only Rotary's own keys come across")
        #expect(!Preferences.migrate(from: ["activeConnection": "other"], into: defaults), "never overwrites")
        #expect(defaults.string(forKey: "activeConnection") == "wisprFlow")
        defaults.removePersistentDomain(forName: suite)
    }

    private func reopen(_ defaults: UserDefaults) -> RotaryModel {
        RotaryModel(monitor: nil, defaults: defaults, loginItem: FakeLoginItem(), systemAudio: nil, buttonRule: nil)
    }
}
