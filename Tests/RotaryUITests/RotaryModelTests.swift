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
        let reread = reopen(defaults)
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
        let defaults = emptyDefaults()
        let legacy: [String: Any] = ["activeConnection": "wisprFlow", "shortcut.other": "0:k1", "unrelated": 1]
        #expect(Preferences.migrate(from: legacy, into: defaults))
        #expect(defaults.string(forKey: "activeConnection") == "wisprFlow")
        #expect(defaults.string(forKey: "shortcut.other") == "0:k1")
        #expect(defaults.object(forKey: "unrelated") == nil, "only Rotary's own keys come across")
        #expect(!Preferences.migrate(from: ["activeConnection": "other"], into: defaults), "never overwrites")
        #expect(defaults.string(forKey: "activeConnection") == "wisprFlow")
    }
}
