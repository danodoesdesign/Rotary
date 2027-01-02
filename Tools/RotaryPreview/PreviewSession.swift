import AppKit
import Foundation
import Observation
import RotaryCore
import RotaryUI
import SwiftUI

/// What the window and the menu bar item share: Rotary's own model, told about
/// pretend devices as well as whatever is really plugged in.
///
/// With a real device it does what Rotary does. A pretend one presses no keys.
@Observable
@MainActor
final class PreviewSession {
    enum Page {
        case menu, squeezes, test
    }

    let model: RotaryModel
    let test: TingTest
    let squeezes: SqueezeTest
    var page = Page.menu
    var appearance = Appearance.automatic

    var isPhonePluggedIn = false {
        didSet { phone.isPretending = isPhonePluggedIn }
    }
    var isAdapterPluggedIn = false {
        didSet { ting.isPretending = isAdapterPluggedIn }
    }

    enum Appearance: String, CaseIterable, Identifiable {
        case automatic = "Automatic"
        case light = "Light"
        case dark = "Dark"

        var id: Self { self }

        var colourScheme: ColorScheme? {
            switch self {
            case .automatic: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    private let phone: PreviewPhone
    private let ting: PreviewTing
    private let button: PreviewButton
    private let hold: PreviewHold
    private let tape: SqueezeTape
    private var heard = ""

    /// The one the app runs: it uses the Mac's sound, keys and Karabiner. Its
    /// rule for the button sits above the installed Rotary's, and only while
    /// the preview runs with the POP Phone chosen.
    static func live() -> PreviewSession {
        // The installed Rotary has the POP Phone, so begin with the other one.
        UserDefaults.standard.register(defaults: [
            "device": ChosenDevice.ting.rawValue, "menuBarSymbolName": "phone.badge.waveform",
        ])
        let tape = SqueezeTape()
        return PreviewSession(
            remoteWatcher: SiriRemoteWatcher(),
            ting: PreviewTing(ear: AdapterEar { tape.add($0, $1, $2) }), tape: tape, systemAudio: CoreAudioSystemAudio(),
            buttonRule: KarabinerButtonRule(prefix: PreviewIdentity.rulePrefix, isTemporary: true),
            keys: KeyPresser(), radio: RadioSpeaker())
    }

    init(
        remoteWatcher: (any RemoteWatching)? = nil,
        defaults: UserDefaults = .standard, phone: PreviewPhone = PreviewPhone(), ting: PreviewTing = PreviewTing(),
        test: TingTest = TingTest(), tape: SqueezeTape = SqueezeTape(), squeezes: SqueezeTest? = nil,
        systemAudio: (any SystemAudioControlling)? = nil,
        buttonRule: KarabinerButtonRule? = nil, keys: (any KeyPressing)? = nil,
        hold: PreviewHold = PreviewHold(), radio: (any RadioPlaying)? = nil
    ) {
        self.hold = hold
        self.phone = phone
        self.ting = ting
        self.test = test
        self.tape = tape
        self.squeezes = squeezes ?? SqueezeTest(tape: tape)
        // Keep remote keys out of the wired test tape and its pretend-device gates.
        let remote = RemotePanel(watcher: remoteWatcher, keys: keys, defaults: defaults)
        let keys = keys.map { PreviewKeys($0) { ting.isPretending || hold.isPretending } }
        button = PreviewButton(real: buttonRule.map { ButtonListener($0) })
        model = RotaryModel(
            remote: remote, monitor: phone, defaults: defaults, loginItem: PretendLoginItem(), systemAudio: systemAudio,
            buttonRule: buttonRule, micScript: MicSwitchScript(folder: PreviewIdentity.name), ting: ting,
            keys: keys, button: button, buttonHold: hold, radio: radio)
        keys?.onKey = { [tape] in tape.note("key", $0) }
        ting.onHeard = { [weak self] in self?.heard($0, $1, $2) }
        self.squeezes.restart = { [model] in
            model.stop()
            await model.start()
        }
        self.squeezes.obstacle = { [weak self] in self?.obstacle }
        self.squeezes.settings = {
            let names = ["tingMode", "tingTakesInput", "tingListensForClick", "tingRadioClick", "tingRadioSound"]
            return names.map { "\($0) \(defaults.object(forKey: $0) ?? "unset")" }.joined(separator: ", ")
                + ", keys allowed \(keys?.isAllowed ?? false)"
        }
    }

    // MARK: The squeeze test

    private var obstacle: String? {
        if !model.tingEnabled { return "Enable the Ting in Settings first." }
        if model.device != .ting { return "Choose the Ting in Rotary’s menu first." }
        return ting.isPluggedIn ? nil : "Plug the Ting’s adapter into your Mac first."
    }

    private func heard(_ state: TingState, _ isPluggedIn: Bool, _ isSqueezed: Bool) {
        let now = "\(state), \(isPluggedIn ? "plugged in" : "unplugged"), \(isSqueezed ? "squeezed" : "let go")"
        guard now != heard else { return }
        heard = now
        tape.note("rotary", now)
        if squeezes.isHeard != isSqueezed { squeezes.handle(isSqueezed: isSqueezed) }
    }

    /// Rotary stays on: this is about what it does.
    func openSqueezes() {
        isAdapterPluggedIn = false
        page = .squeezes
    }

    func closeSqueezes() {
        squeezes.close()
        page = .menu
    }

    func start() {
        Task { await model.start() }
    }

    func stop() {
        squeezes.close()
        test.stop()
        model.stop()
    }

    func sayHello() {
        ting.pretend.squeeze()
    }

    /// - Parameter seconds: How long it is held, which only counts if Rotary
    ///   is asked to mind that.
    func pressButton(for seconds: Double = 0.2) {
        hold.pretendLength = .seconds(seconds)
        button.pretendToPress()
        hold.pretendLength = nil
    }

    // MARK: The guided test

    func openTest() {
        isAdapterPluggedIn = false
        // The test listens to the adapter itself.
        model.stop()
        page = .test
    }

    func closeTest() {
        test.stop()
        page = .menu
        start()
    }
}
