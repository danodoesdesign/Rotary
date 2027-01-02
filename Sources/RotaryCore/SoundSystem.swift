import CoreAudio
import Foundation

/// What Rotary knows of the Mac's sound: its devices, the two in use, and who
/// is recording.
///
/// macOS can take half a second to answer any question about these, above all
/// while a device comes, goes or is switched to. So everything is asked, and
/// changed, on a queue of its own. The main thread, which draws, only ever
/// sees the last answers and hears when there are new ones.
///
/// It reads and writes only the Mac's choices, which needs no permission.
public final class SoundSystem: @unchecked Sendable {
    public static let shared = SoundSystem()

    /// What is asked of macOS. Tests have their own.
    struct Source: Sendable {
        var devices: @Sendable () -> [AudioDevice] = AudioDeviceList.read
        var current: @Sendable (SoundSide) -> String? = SoundSystem.readCurrent
        var select: @Sendable (AudioDevice, SoundSide) -> Bool = SoundSystem.write
        var recorders: @Sendable () -> [String] = SoundSystem.readRecorders
        /// Calls back on the queue whenever the devices or the choices change.
        var watch: @Sendable (DispatchQueue, @escaping @Sendable () -> Void) -> Void = SoundSystem.watch
    }

    /// One who wants to hear of changes, for as long as this is kept.
    public final class Observation: Sendable {
        private let end: @Sendable () -> Void
        init(end: @escaping @Sendable () -> Void) { self.end = end }
        deinit { end() }
    }

    private struct Known {
        var devices: [AudioDevice]
        var current: [SoundSide: String]
        var recorders: [String] = []
    }

    private let source: Source
    private let queue = DispatchQueue(label: "org.example.review.Rotary.sound", qos: .userInitiated)
    /// How long macOS gets to agree with a choice made here.
    private let settling: TimeInterval

    private let lock = NSLock()
    // Guarded by `lock`.
    private var known: Known?
    /// Choices made here that macOS may not have caught up with.
    private var chosen: [SoundSide: (identifier: String, turn: Int)] = [:]
    private var turn = 0
    private var isReloading = false
    private var isWatching = false
    private var observers: [Int: @MainActor () -> Void] = [:]
    private var nextObserver = 0

    // Accessed only on the sound queue. The driver stays present between holds.
    static let remoteInputUID = "org.example.review.Rotary.RemoteMicrophone"
    private var previousRemoteInput: AudioDevice?

    init(_ source: Source = Source(), settling: TimeInterval = 0.3) {
        self.source = source
        self.settling = settling
    }

    // MARK: What is known

    public var devices: [AudioDevice] { read(\.devices) }

    public func current(_ side: SoundSide) -> String? { read(\.current)[side] }

    /// The identifiers of the apps that were recording at the last `askWhoRecords`.
    public var recorders: [String] { read(\.recorders) }

    private func read<Value>(_ path: KeyPath<Known, Value>) -> Value {
        if let value = lock.withLock({ known?[keyPath: path] }) { return value }
        // Only the very first question has to wait.
        queue.sync { if lock.withLock({ known == nil }) { load() } }
        return lock.withLock { known![keyPath: path] }
    }

    // MARK: Asking and changing

    /// Asks for the devices and the choices again, and then tells everybody.
    public func reload() {
        let isNeeded = lock.withLock {
            defer { isReloading = true }
            return !isReloading
        }
        guard isNeeded else { return }
        queue.async { [self] in
            // Whatever changes from here on needs another look.
            lock.withLock { isReloading = false }
            load()
            tellObservers()
        }
    }

    /// Uses a device from now on. macOS is told in its own time.
    /// - Returns: `false` if there is no such device.
    public func select(_ identifier: String, for side: SoundSide) -> Bool {
        guard let device = devices.first(where: { $0.uid == identifier && $0.has(side) }) else { return false }
        let turn = lock.withLock {
            self.turn += 1
            chosen[side] = (identifier, self.turn)
            known?.current[side] = identifier
            return self.turn
        }
        queue.async { [self] in
            guard source.select(device, side) else { return settle(side, turn) }
            queue.asyncAfter(deadline: .now() + settling) { [weak self] in self?.settle(side, turn) }
        }
        return true
    }

    /// From here on, what macOS says counts again.
    private func settle(_ side: SoundSide, _ turn: Int) {
        let isLatest = lock.withLock {
            guard chosen[side]?.turn == turn else { return false }
            chosen[side] = nil
            return true
        }
        if isLatest { reload() }
    }

    /// Finds out which other apps are recording. What is asked for here is
    /// asked before anything that is changed after it.
    public func askWhoRecords(then done: @escaping @MainActor @Sendable () -> Void) {
        _ = devices
        queue.async { [self] in
            let recorders = source.recorders()
            lock.withLock { known?.recorders = recorders }
            DispatchQueue.main.async { MainActor.assumeIsolated(done) }
        }
    }

    /// Serialize both edges with other sound changes, including a release
    /// that arrives while Core Audio is still processing the first switch.
    package func remoteInputHeld(_ held: Bool,
                                 onReady: @escaping @MainActor @Sendable () -> Void = {},
                                 onFailure: @escaping @MainActor @Sendable () -> Void) {
        queue.async { [self] in
            let target: AudioDevice
            if held {
                guard previousRemoteInput == nil else { DispatchQueue.main.async(execute: onFailure); return }
                let inputs = source.devices().filter { $0.has(.input) }
                guard let current = source.current(.input),
                      let previous = inputs.first(where: { $0.uid == current }),
                      let remote = inputs.first(where: { $0.uid == Self.remoteInputUID }) else {
                    DispatchQueue.main.async(execute: onFailure)
                    return
                }
                guard current != remote.uid else { DispatchQueue.main.async(execute: onReady); return }
                previousRemoteInput = previous
                target = remote
            } else {
                guard let previous = previousRemoteInput else { return }
                previousRemoteInput = nil
                // Preserve a new choice made in Settings or another app.
                guard source.current(.input) == Self.remoteInputUID else { return }
                target = previous
            }
            guard source.select(target, .input) else {
                previousRemoteInput = nil
                DispatchQueue.main.async(execute: onFailure)
                return
            }
            // A successful setter can return before the default changes.
            // Wait off the main thread so a queued release sees the real UID.
            let deadline = ProcessInfo.processInfo.systemUptime + settling
            while source.current(.input) != target.uid && ProcessInfo.processInfo.systemUptime < deadline {
                Thread.sleep(forTimeInterval: 0.005)
            }
            let settled = source.current(.input) == target.uid
            DispatchQueue.main.async(execute: settled ? onReady : onFailure)
            reload()
        }
    }

    /// Waits until macOS has been told everything, before quitting.
    public func finish() { queue.sync {} }

    /// Calls `onChange` after every change, until what this returns is let go.
    public func observe(_ onChange: @escaping @MainActor () -> Void) -> Observation {
        let (id, isFirst) = lock.withLock {
            defer { (nextObserver, isWatching) = (nextObserver + 1, true) }
            observers[nextObserver] = onChange
            return (nextObserver, !isWatching)
        }
        if isFirst { queue.async { [self] in source.watch(queue) { [weak self] in self?.reload() } } }
        return Observation { [weak self] in
            self?.lock.withLock { self?.observers[id] = nil }
        }
    }

    // MARK: On the queue

    private func load() {
        let devices = source.devices()
        let current = SoundSide.allCases.reduce(into: [SoundSide: String]()) { $0[$1] = source.current($1) }
        lock.withLock {
            var new = Known(devices: devices, current: current, recorders: known?.recorders ?? [])
            for (side, choice) in chosen where devices.contains(where: { $0.uid == choice.identifier }) {
                new.current[side] = choice.identifier
            }
            known = new
        }
    }

    private func tellObservers() {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated {
                // One may stop another.
                for id in lock.withLock({ observers.keys.sorted() }) { lock.withLock { observers[id] }?() }
            }
        }
    }
}

// MARK: Core Audio

extension SoundSystem {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ side: SoundSide) -> AudioObjectPropertyAddress {
        AudioObjectID.address(
            side == .input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice)
    }

    private static func readCurrent(_ side: SoundSide) -> String? {
        var address = address(side)
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &object) == noErr,
            object != AudioObjectID(kAudioObjectUnknown)
        else { return nil }
        return AudioDeviceList.identifier(of: object)
    }

    private static func write(_ device: AudioDevice, _ side: SoundSide) -> Bool {
        var address = address(side)
        // The device may have come back as another object since.
        guard var object = AudioDeviceList.object(of: device.uid) else { return false }
        let size = UInt32(MemoryLayout<AudioObjectID>.size)
        return AudioObjectSetPropertyData(system, &address, 0, nil, size, &object) == noErr
    }

    private static func watch(_ queue: DispatchQueue, _ onChange: @escaping @Sendable () -> Void) {
        for selector in [
            kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDefaultOutputDevice,
        ] {
            var address = AudioObjectID.address(selector)
            AudioObjectAddPropertyListenerBlock(system, &address, queue) { _, _ in onChange() }
        }
    }

    /// Every process but this one that is recording: what lights the orange
    /// dot. One without a bundle identifier is `pid:` and its number.
    private static func readRecorders() -> [String] {
        let own = ProcessInfo.processInfo.processIdentifier
        return system.values(kAudioHardwarePropertyProcessObjectList, of: AudioObjectID(kAudioObjectUnknown))
            .compactMap { process in
                guard process.value(kAudioProcessPropertyIsRunningInput, or: UInt32(0)) ?? 0 != 0 else { return nil }
                let pid = process.value(kAudioProcessPropertyPID, or: Int32(-1)) ?? -1
                guard pid != own else { return nil }
                return process.string(kAudioProcessPropertyBundleID).flatMap { $0.isEmpty ? nil : $0 } ?? "pid:\(pid)"
            }
    }
}
