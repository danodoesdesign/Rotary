import Foundation
import MenuBarUI
import RotaryCore
import os

@testable import RotaryUI

/// A login item that remembers what was written to it, so the model's
/// launch-at-login wiring can be tested without touching `SMAppService`.
final class FakeLoginItem: LoginItemManaging, @unchecked Sendable {
    private let enabled: OSAllocatedUnfairLock<Bool>

    init(isEnabled: Bool = false) {
        enabled = OSAllocatedUnfairLock(initialState: isEnabled)
    }

    var isEnabled: Bool {
        enabled.withLock { $0 }
    }

    func setEnabled(_ isEnabled: Bool) throws {
        enabled.withLock { $0 = isEnabled }
    }
}

/// A login item whose registration always fails, so the model's snap-back to
/// the real registration state can be tested.
struct FailingLoginItem: LoginItemManaging {
    struct Failure: Error {}

    var isEnabled: Bool { false }

    func setEnabled(_ isEnabled: Bool) throws {
        throw Failure()
    }
}

/// A Ting that is whatever a test says it is.
@MainActor
final class FakeTing: TingWatching {
    var state = TingState.noAdapter { didSet { onChange?() } }
    var level: Float = 0
    var isPluggedIn = false { didSet { onChange?() } }
    var isListening = false
    var listensForClick = true
    var isSqueezed = false { didSet { onChange?() } }
    var adapterName: String? = "USB Audio Device"
    private(set) var isWatching = false
    private(set) var refreshes = 0
    private var onChange: (@MainActor () -> Void)?

    func start(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        isWatching = true
        onChange()
    }
    func stop() {
        onChange = nil
        isWatching = false
    }
    func refresh() { refreshes += 1 }
}

/// A POP Phone that is plugged in when a test says so.
final class FakePhone: PopPhoneMonitoring, @unchecked Sendable {
    private(set) var onChange: (@Sendable (PopPhoneState) -> Void)?

    var isWatching: Bool { onChange != nil }

    func start(onChange: @escaping @Sendable (PopPhoneState) -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
    func plug(_ isIn: Bool) { onChange?(PopPhoneState(connection: isIn ? .connected : .disconnected)) }
}

/// A POP Phone button that is pressed when a test says so.
@MainActor
final class FakeButton: ButtonListening {
    private var onPress: (@MainActor () -> Void)?
    private var onLetGo: (@MainActor () -> Void)?
    var isListening: Bool { onPress != nil }

    func start(onPress: @escaping @MainActor () -> Void, onLetGo: @escaping @MainActor () -> Void) {
        (self.onPress, self.onLetGo) = (onPress, onLetGo)
    }
    func stop() { (onPress, onLetGo) = (nil, nil) }
    func press() { onPress?() }
    func letGo() { onLetGo?() }
}

/// Follows a hold for as long as a test says.
@MainActor
final class FakeHold: ButtonHolding {
    private(set) var isHeld = false
    private(set) var signals = 0
    private var onChange: (@MainActor () -> Void)?
    var isListening: Bool { onChange != nil }

    func start(onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { (onChange, isHeld) = (nil, false) }
    func press() {
        isHeld = true
        onChange?()
    }
    func letGo() {
        isHeld = false
        onChange?()
    }
    func letGoSignalled() { signals += 1 }
}

/// Writes down which keys it was asked to press.
@MainActor
final class FakeKeys: KeyPressing {
    var isAllowed = true
    private(set) var log: [String] = []
    private(set) var held: KeyChord?
    private(set) var taps: [KeyChord] = []

    func askForPermission() { log.append("ask") }
    func press(_ chord: KeyChord) {
        held = chord
        log.append("press")
    }
    func release() {
        held = nil
        log.append("release")
    }
    func tap(_ chord: KeyChord) {
        taps.append(chord)
        log.append("tap")
    }
}

/// Writes down what it was asked to play.
@MainActor
final class FakeRadio: RadioPlaying {
    var isReady = false
    var onPlay: (@MainActor (RadioClick) -> Void)?
    private(set) var played: [RadioClick] = []
    private(set) var sounds: [RadioSound] = []
    func play(_ click: RadioClick, as sound: RadioSound) {
        sounds.append(sound)
        played.append(click)
        onPlay?(click)
    }
    /// It sounds until a test says otherwise.
    var isSounding = false
    func fallSilent() async {
        while isSounding, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
    }
}

/// Empty settings of a test's own. They are kept in the temporary folder, not
/// among the real ones, which macOS never clears out.
func emptyDefaults() -> UserDefaults {
    UserDefaults(suiteName: FileManager.default.temporaryDirectory.appending(path: "RotaryUITests.\(UUID().uuidString)").path)!
}

/// A model with a private UserDefaults suite, no monitor, and an injected login
/// item — hardware-free, and never reads the user's real preferences.
/// - Parameter old: Settings from an earlier version.
@MainActor
func makeModel(
    loginItem: any LoginItemManaging = FakeLoginItem(), device: ChosenDevice = .popPhone,
    phone: (any PopPhoneMonitoring)? = nil, ting: (any TingWatching)? = nil,
    keys: (any KeyPressing)? = nil, button: (any ButtonListening)? = nil, hold: (any ButtonHolding)? = nil,
    radio: (any RadioPlaying)? = nil, settling: Duration = .milliseconds(20), sound: (any SoundSelecting)? = nil,
    audio: (any SystemAudioControlling)? = nil, old: [String: Any] = [:]
) -> (model: RotaryModel, defaults: UserDefaults) {
    let defaults = emptyDefaults()
    defaults.set(device.rawValue, forKey: "device")
    for (key, value) in old { defaults.set(value, forKey: key) }
    let model = RotaryModel(
        monitor: phone, defaults: defaults, loginItem: loginItem, systemAudio: audio,
        soundSelection: sound, soundSettling: .zero, buttonRule: nil, ting: ting, keys: keys, button: button, buttonHold: hold, radio: radio, settling: settling)
    return (model, defaults)
}

/// A model that starts from what another has saved.
@MainActor
func reopen(_ defaults: UserDefaults, phone: (any PopPhoneMonitoring)? = nil, sound: (any SoundSelecting)? = nil)
    -> RotaryModel
{
    RotaryModel(
        monitor: phone, defaults: defaults, loginItem: FakeLoginItem(), systemAudio: nil, soundSelection: sound,
        soundSettling: .zero, buttonRule: nil, ting: nil,
        keys: nil, buttonHold: nil, radio: nil)
}

/// The Mac's sound, made up. It has a phone and an adapter once plugged in.
@MainActor
final class FakeSound: SoundSelecting {
    static let phone = [
        AudioDevice(uid: "phone:in", name: PopPhoneIdentifier.audioDeviceName, model: "", outputChannels: 0),
        AudioDevice(uid: "phone:out", name: PopPhoneIdentifier.audioDeviceName, model: "", inputChannels: 0),
    ]
    static let adapter = [AudioDevice(uid: "adapter", name: "USB Audio Device", model: "")]
    private static let mac = [
        AudioDevice(uid: "BuiltInMicrophoneDevice", name: "Mac Microphone", model: "", outputChannels: 0),
        AudioDevice(uid: "BuiltInSpeakerDevice", name: "Mac Speakers", model: "", inputChannels: 0),
        AudioDevice(uid: "studio", name: "Studio", model: ""),
    ]

    private(set) var list = FakeSound.mac
    var input = "studio"
    var output = "studio"
    /// Everything Rotary has moved it to.
    private(set) var selected: [String] = []
    private var onChange: (@MainActor () -> Void)?

    func devices() -> [AudioDevice] { list }
    func current(_ side: SoundSide) -> String? { side == .input ? input : output }
    func select(_ identifier: String, for side: SoundSide) -> Bool {
        guard list.contains(where: { $0.uid == identifier }) else { return false }
        if side == .input { input = identifier } else { output = identifier }
        selected.append(identifier)
        return true
    }
    func startObserving(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopObserving() { onChange = nil }

    func plug(_ devices: [AudioDevice]) {
        list += devices
        onChange?()
    }
    /// macOS picks something itself when a device in use goes.
    func unplug(_ devices: [AudioDevice]) {
        list.removeAll { devices.contains($0) }
        if !list.contains(where: { $0.uid == input }) { input = "BuiltInMicrophoneDevice" }
        if !list.contains(where: { $0.uid == output }) { output = "BuiltInSpeakerDevice" }
        onChange?()
    }
    func pick(input: String) {
        self.input = input
        onChange?()
    }
}

/// The same made-up sound, seen as microphones, with Hex recording all day.
final class FakeMicrophones: SystemAudioControlling, @unchecked Sendable {
    private let sound: FakeSound
    init(_ sound: FakeSound) { self.sound = sound }

    func defaultInputName() -> String? {
        MainActor.assumeIsolated { sound.list.first { $0.uid == sound.input }?.name }
    }
    func setDefaultInput(named name: String) -> Bool {
        MainActor.assumeIsolated {
            sound.list.first { $0.name == name }.map { sound.select($0.uid, for: .input) } ?? false
        }
    }
    func builtInInputName() -> String? { "Mac Microphone" }
    func capturingInputBundleIdentifiers() -> [String] { ["anomaly.hex"] }
    func refresh(_ done: @escaping @MainActor @Sendable () -> Void) { MainActor.assumeIsolated(done) }
    func startObserving(watchedDeviceNamed watchedName: String, onChange: @escaping @Sendable () -> Void) {}
    func stopObserving() {}
}
