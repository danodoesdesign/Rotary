import CoreAudio
import Foundation

/// Reads and steers the macOS audio input selection, and reports which
/// processes are capturing input. This is the seam the Wispr Flow mic-swap
/// sits on: `CoreAudioSystemAudio` is the live Core Audio implementation;
/// tests drive a fake.
///
/// Everything here is metadata — the default-input selection and a device's
/// "running somewhere" flag — so it needs **no** microphone permission (that is
/// only required to pull audio samples, which this never does).
public protocol SystemAudioControlling: AnyObject, Sendable {
    /// The current default input device's name, or `nil` if there is none.
    func defaultInputName() -> String?

    /// Makes the named device the default input. Returns `false` if no input
    /// device with that name exists or Core Audio rejects the change.
    @discardableResult
    func setDefaultInput(named name: String) -> Bool

    /// The built-in microphone's name, resolved by its stable device UID, used
    /// as the restore target of last resort.
    func builtInInputName() -> String?

    /// The bundle identifiers of every process other than this one that is
    /// running audio input (`kAudioProcessPropertyIsRunningInput`, the signal
    /// behind the orange mic dot), as of the last `refresh`. A process without a bundle
    /// identifier is reported as `pid:<number>`. This is how a Flow session is
    /// told apart from the always-on capturers, such as Siri's speech
    /// listener or the level meter in Sound settings, which would otherwise
    /// pin the handset forever.
    func capturingInputBundleIdentifiers() -> [String]

    /// Finds out anew who is recording, which can take a moment, and then calls
    /// `done`. A microphone set after this call is set after the look.
    @MainActor func refresh(_ done: @escaping @MainActor @Sendable () -> Void)

    /// Starts watching for changes to the default input, the device list, and
    /// `watchedName`'s running state. `onChange` is invoked, on any thread,
    /// whenever any of them may have changed; the caller re-reads and reacts.
    func startObserving(watchedDeviceNamed watchedName: String, onChange: @escaping @Sendable () -> Void)
    func stopObserving()
}

/// Live Core Audio implementation of ``SystemAudioControlling``, by way of
/// `SoundSystem`, so nothing here holds up the main thread.
///
/// It is used on the main thread only, which is what `@unchecked Sendable`
/// reflects.
public final class CoreAudioSystemAudio: SystemAudioControlling, @unchecked Sendable {
    private let system: SoundSystem
    private var observation: SoundSystem.Observation?
    private var running: RunningListener?

    public init(_ system: SoundSystem = .shared) {
        self.system = system
    }

    // MARK: Reads

    public func defaultInputName() -> String? {
        let identifier = system.current(.input)
        return system.devices.first { $0.uid == identifier }?.name
    }

    @discardableResult
    public func setDefaultInput(named name: String) -> Bool {
        guard let device = Self.input(named: name, in: system.devices) else { return false }
        return system.select(device.uid, for: .input)
    }

    public func builtInInputName() -> String? {
        system.devices.first { $0.uid == "BuiltInMicrophoneDevice" }?.name
    }

    public func capturingInputBundleIdentifiers() -> [String] { system.recorders }

    @MainActor public func refresh(_ done: @escaping @MainActor @Sendable () -> Void) {
        system.askWhoRecords(then: done)
    }

    /// Restricted to devices that have input channels, so an output device
    /// sharing a name can't be matched.
    private static func input(named name: String, in devices: [AudioDevice]) -> AudioDevice? {
        devices.first { $0.name == name && $0.has(.input) }
    }

    // MARK: Observation

    public func startObserving(watchedDeviceNamed watchedName: String, onChange: @escaping @Sendable () -> Void) {
        stopObserving()
        let running = RunningListener(onChange)
        running.follow(Self.input(named: watchedName, in: system.devices)?.object)
        self.running = running
        observation = system.observe { [system] in
            // The device may have been unplugged, or be back as another object.
            running.follow(Self.input(named: watchedName, in: system.devices)?.object)
            onChange()
        }
    }

    public func stopObserving() {
        observation = nil
        running?.follow(nil)
        running = nil
    }
}

/// Hears when a device starts or stops being used by anybody.
private final class RunningListener: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.example.review.Rotary.running", qos: .userInitiated)
    private let listener: AudioObjectPropertyListenerBlock
    /// Touched only on `queue`.
    private var device: AudioObjectID?

    init(_ onChange: @escaping @Sendable () -> Void) {
        listener = { _, _ in onChange() }
    }

    func follow(_ new: AudioObjectID?) {
        queue.async { [self] in
            guard new != device else { return }
            var address = AudioObjectID.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
            if let device { AudioObjectRemovePropertyListenerBlock(device, &address, queue, listener) }
            device = new
            if let new { AudioObjectAddPropertyListenerBlock(new, &address, queue, listener) }
        }
    }
}
