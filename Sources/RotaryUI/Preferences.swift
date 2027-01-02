import Foundation
import RotaryCore

/// Rotary's persisted settings, with every UserDefaults key in one place,
/// mirroring Latte's `Preferences`. The key strings are part of the installed
/// contract and must not change.
///
/// Launch-at-login is deliberately absent: `SMAppService` is the source of
/// truth for it (see `RotaryModel.launchAtLoginEnabled`), so storing a copy
/// here could only drift from the real registration — exactly as in Latte.
@MainActor
final class Preferences {
    enum Key: String, CaseIterable {
        case menuBarSymbol = "menuBarSymbolName"
        case showOnlyWhileConnected
        case wiredEnabled
        case detectPhone = "detect.popPhone"
        case detectTing = "detect.ting"
        case detectRemote = "detect.siriRemote"
        case showWaveform
        /// A `ChosenDevice` raw value.
        case device
        /// A `TingColour` raw value.
        case tingColour
        // The shortcuts. Empty for one that was cleared.
        case popPhoneStart = "shortcut.popPhone.start"
        case popPhoneStop = "shortcut.popPhone.stop"
        case popPhoneHold = "shortcut.popPhone.hold"
        case popPhoneDown = "shortcut.popPhone.down"
        case popPhoneUp = "shortcut.popPhone.up"
        case tingHold = "shortcut.ting.hold"
        case tingStart = "shortcut.ting.start"
        case tingEnd = "shortcut.ting.end"
        case remoteKeys = "shortcut.siriRemote"
        case remoteMicOnly = "siriRemote.micOnly" // legacy
        case remoteMicHold = "siriRemote.shortcutWhileHeld"
        case remoteSwitchInput = "siriRemote.switchInputWhileHeld"
        case remoteMicrophone = "siriRemote.useMicWithHex"
        case remoteHolds = "siriRemote.holdButtons"
        /// A `PopPhoneShortcutMode` raw value.
        case popPhoneMode
        /// A `TingShortcutMode` raw value.
        case tingMode
        case tingListensForClick
        /// Whether the Mac's sound moves to each device by itself.
        case popPhoneTakesSound
        case tingTakesInput
        case tingRadioClick
        /// A `RadioSound` raw value.
        case tingRadioSound
        /// Where the Mac's sound was, as JSON.
        case soundMemory

        // From when each device had one shortcut with a switch. Read for
        // migration only.
        case popPhoneShortcutOn
        case popPhoneShortcut = "shortcut.popPhone"
        case tingShortcutOn
        case tingShortcut = "shortcut.ting"

        // From when the button had Connections. Read for migration only.
        /// The app the button started, or empty for none.
        case activeConnection
        case shortcutWisprFlow = "shortcut.wisprFlow"
        case enabledConnections
        case wisprFlowEnabled
        case buttonShortcut
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if defaults === UserDefaults.standard {
            Self.migrateLegacyDomainIfNeeded()
        }
    }

    func bool(_ key: Key, default fallback: Bool = false) -> Bool {
        defaults.object(forKey: key.rawValue) as? Bool ?? fallback
    }

    func set(_ value: Bool, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    func string(_ key: Key) -> String? {
        defaults.string(forKey: key.rawValue)
    }

    func set(_ value: String?, for key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }

    // MARK: Sound

    var soundMemory: SoundSwitch.Memory {
        get {
            string(.soundMemory).flatMap { try? JSONDecoder().decode(SoundSwitch.Memory.self, from: Data($0.utf8)) }
                ?? SoundSwitch.Memory()
        }
        set { set((try? JSONEncoder().encode(newValue)).map { String(decoding: $0, as: UTF8.self) }, for: .soundMemory) }
    }

    // MARK: Shortcuts

    // The old dictation mode used Fn independently of the button's ordinary
    // mapping. An empty string means the user explicitly removed the hold.
    var remoteMicHold: KeyboardShortcutSpec? {
        get {
            guard let value = string(.remoteMicHold) else {
                return remoteMicrophone && !bool(.remoteMicOnly)
                    ? KeyboardShortcutSpec(keyCode: nil, modifiers: .function) : nil
            }
            guard let shortcut = KeyboardShortcutSpec(encoded: value),
                  shortcut.keyCode.map({ RemoteKeyGroup.names[$0] != nil }) ?? true else { return nil }
            return shortcut
        }
        set { set(newValue?.encoded ?? "", for: .remoteMicHold) }
    }

    var remoteMicrophone: Bool {
        get { bool(.remoteMicrophone) }
        set { set(newValue, for: .remoteMicrophone) }
    }

    var remoteHolds: Set<RemoteButton> {
        get { Set((defaults.stringArray(forKey: Key.remoteHolds.rawValue) ?? []).compactMap(RemoteButton.init(rawValue:))) }
        set { defaults.set(newValue.map(\.rawValue).sorted(), forKey: Key.remoteHolds.rawValue) }
    }

    var remoteShortcuts: [RemoteButton: KeyboardShortcutSpec] {
        get {
            guard let text = string(.remoteKeys),
                let map = try? JSONDecoder().decode([String: String].self, from: Data(text.utf8)) else { return [:] }
            return RemoteButton.allCases.reduce(into: [:]) { result, button in
                if let value = map[button.rawValue], let key = KeyboardShortcutSpec(encoded: value),
                    key.keyCode.map({ RemoteKeyGroup.names[$0] != nil }) ?? true {
                    result[button] = key
                }
            }
        }
        set {
            let map = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.rawValue, $0.value.encoded) })
            set((try? JSONEncoder().encode(map)).map { String(decoding: $0, as: UTF8.self) }, for: .remoteKeys)
        }
    }

    func shortcut(_ slot: ShortcutSlot) -> KeyboardShortcutSpec? {
        string(slot.key).flatMap(KeyboardShortcutSpec.init(encoded:))
    }

    func set(_ shortcut: KeyboardShortcutSpec?, for slot: ShortcutSlot) {
        set(shortcut?.encoded ?? "", for: slot.key)
    }

    /// Carries over what each device's one shortcut was, once. The POP Phone
    /// pressed it to start and to stop. The Ting held it, or did the same.
    func migrateShortcuts() {
        if string(.popPhoneStart) == nil, string(.popPhoneStop) == nil {
            let isOn = bool(.popPhoneShortcutOn, default: connectionWasOn)
            let keys = (string(.popPhoneShortcut) ?? connectionShortcut)
                .flatMap(KeyboardShortcutSpec.init(encoded:)) ?? .defaultButtonShortcut
            for slot in [ShortcutSlot.popPhoneStart, .popPhoneStop] { set(isOn ? keys : nil, for: slot) }
        }
        if ShortcutSlot.ofTheTing.allSatisfy({ string($0.key) == nil }) {
            let keys = bool(.tingShortcutOn, default: true)
                ? string(.tingShortcut).flatMap(KeyboardShortcutSpec.init(encoded:)) : nil
            let wasPressedTwice = string(.tingMode) == "toggle"
            if wasPressedTwice { set(TingShortcutMode.press.rawValue, for: .tingMode) }
            set(wasPressedTwice ? nil : keys, for: .tingHold)
            for slot in [ShortcutSlot.tingStart, .tingEnd] { set(wasPressedTwice ? keys : nil, for: slot) }
        }
    }

    // MARK: From Connections

    /// Whether the button started anything.
    private var connectionWasOn: Bool {
        if let app = string(.activeConnection) ?? string(.enabledConnections) { return !app.isEmpty }
        return bool(.wisprFlowEnabled, default: true)
    }

    /// The shortcut the button pressed, whichever app that was for.
    private var connectionShortcut: String? {
        let app = string(.activeConnection).flatMap { $0.isEmpty ? nil : $0 } ?? "wisprFlow"
        return defaults.string(forKey: "shortcut.\(app)") ?? string(.shortcutWisprFlow) ?? string(.buttonShortcut)
    }
}
