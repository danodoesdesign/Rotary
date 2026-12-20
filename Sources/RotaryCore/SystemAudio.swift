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
    /// currently running audio input (`kAudioProcessPropertyIsRunningInput`,
    /// the signal behind the orange mic dot). A process without a bundle
    /// identifier is reported as `pid:<number>`. This is how a Flow session is
    /// told apart from the always-on capturers, such as Siri's speech
    /// listener or the level meter in Sound settings, which would otherwise
    /// pin the handset forever.
    func capturingInputBundleIdentifiers() -> [String]

    /// Starts watching for changes to the default input, the device list, and
    /// `watchedName`'s running state. `onChange` is invoked (on the main thread)
    /// whenever any of them may have changed; the caller re-reads and reacts.
    func startObserving(watchedDeviceNamed watchedName: String, onChange: @escaping @Sendable () -> Void)
    func stopObserving()
}

/// Live Core Audio implementation of ``SystemAudioControlling``.
///
/// All access happens on the main thread: reads are synchronous HAL calls, and
/// the property listeners are registered against `DispatchQueue.main`, so their
/// blocks fire on main too. `@unchecked Sendable` reflects that confinement
/// rather than promising general thread-safety.
public final class CoreAudioSystemAudio: SystemAudioControlling, @unchecked Sendable {
    private let systemObject = AudioObjectID(kAudioObjectSystemObject)

    private var onChange: (@Sendable () -> Void)?
    private var watchedName: String?
    private var defaultListener: AudioObjectPropertyListenerBlock?
    private var devicesListener: AudioObjectPropertyListenerBlock?
    private var runningListener: AudioObjectPropertyListenerBlock?
    private var runningListenerDevice: AudioObjectID = .init(kAudioObjectUnknown)

    public init() {}

    // MARK: Reads

    public func defaultInputName() -> String? {
        let id = defaultInputDeviceID()
        guard id != AudioObjectID(kAudioObjectUnknown) else { return nil }
        return name(of: id)
    }

    @discardableResult
    public func setDefaultInput(named name: String) -> Bool {
        guard let id = inputDeviceID(named: name) else { return false }
        var address = Self.address(kAudioHardwarePropertyDefaultInputDevice)
        var value = id
        let status = AudioObjectSetPropertyData(
            systemObject, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value)
        return status == noErr
    }

    func isRunningSomewhere(named name: String) -> Bool {
        guard let id = inputDeviceID(named: name) else { return false }
        var address = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        guard AudioObjectHasProperty(id, &address) else { return false }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    public func builtInInputName() -> String? {
        for id in allDeviceIDs() where uid(of: id) == "BuiltInMicrophoneDevice" {
            return name(of: id)
        }
        return nil
    }

    public func capturingInputBundleIdentifiers() -> [String] {
        let ownPID = Int32(ProcessInfo.processInfo.processIdentifier)
        var listAddress = Self.address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemObject, &listAddress, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(systemObject, &listAddress, 0, nil, &size, &processes) == noErr else {
            return []
        }
        var identifiers: [String] = []
        for process in processes {
            var runningAddress = Self.address(kAudioProcessPropertyIsRunningInput)
            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(process, &runningAddress, 0, nil, &runningSize, &running) == noErr,
                running != 0
            else { continue }
            var pidAddress = Self.address(kAudioProcessPropertyPID)
            var pid: Int32 = -1
            var pidSize = UInt32(MemoryLayout<Int32>.size)
            _ = AudioObjectGetPropertyData(process, &pidAddress, 0, nil, &pidSize, &pid)
            guard pid != ownPID else { continue }
            var bundleAddress = Self.address(kAudioProcessPropertyBundleID)
            var bundle: Unmanaged<CFString>?
            var bundleSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            if AudioObjectGetPropertyData(process, &bundleAddress, 0, nil, &bundleSize, &bundle) == noErr,
                let value = bundle?.takeRetainedValue() as String?, !value.isEmpty
            {
                identifiers.append(value)
            } else {
                identifiers.append("pid:\(pid)")
            }
        }
        return identifiers
    }

    // MARK: Observation

    public func startObserving(watchedDeviceNamed watchedName: String, onChange: @escaping @Sendable () -> Void) {
        stopObserving()
        self.onChange = onChange
        self.watchedName = watchedName

        let notify: @Sendable () -> Void = { onChange() }

        let defaultBlock: AudioObjectPropertyListenerBlock = { _, _ in notify() }
        var defaultAddress = Self.address(kAudioHardwarePropertyDefaultInputDevice)
        if AudioObjectAddPropertyListenerBlock(systemObject, &defaultAddress, DispatchQueue.main, defaultBlock) == noErr
        {
            defaultListener = defaultBlock
        }

        // The device list changing can mean the handset was (un)plugged, which
        // moves its AudioObjectID — so re-bind the running listener, then notify.
        let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            self?.rebindRunningListener()
            notify()
        }
        var devicesAddress = Self.address(kAudioHardwarePropertyDevices)
        if AudioObjectAddPropertyListenerBlock(systemObject, &devicesAddress, DispatchQueue.main, devicesBlock) == noErr
        {
            devicesListener = devicesBlock
        }

        rebindRunningListener()
    }

    public func stopObserving() {
        if let block = defaultListener {
            var address = Self.address(kAudioHardwarePropertyDefaultInputDevice)
            AudioObjectRemovePropertyListenerBlock(systemObject, &address, DispatchQueue.main, block)
            defaultListener = nil
        }
        if let block = devicesListener {
            var address = Self.address(kAudioHardwarePropertyDevices)
            AudioObjectRemovePropertyListenerBlock(systemObject, &address, DispatchQueue.main, block)
            devicesListener = nil
        }
        removeRunningListener()
        onChange = nil
        watchedName = nil
    }

    /// Points the `IsRunningSomewhere` listener at the watched device's current
    /// AudioObjectID, moving it if the id changed (e.g. after a replug).
    private func rebindRunningListener() {
        guard let watchedName else { return }
        let id = inputDeviceID(named: watchedName) ?? AudioObjectID(kAudioObjectUnknown)
        guard id != runningListenerDevice else { return }
        removeRunningListener()
        guard id != AudioObjectID(kAudioObjectUnknown) else { return }

        let notify = onChange
        let block: AudioObjectPropertyListenerBlock = { _, _ in notify?() }
        var address = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        if AudioObjectAddPropertyListenerBlock(id, &address, DispatchQueue.main, block) == noErr {
            runningListener = block
            runningListenerDevice = id
        }
    }

    private func removeRunningListener() {
        guard let block = runningListener, runningListenerDevice != AudioObjectID(kAudioObjectUnknown) else { return }
        var address = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        AudioObjectRemovePropertyListenerBlock(runningListenerDevice, &address, DispatchQueue.main, block)
        runningListener = nil
        runningListenerDevice = AudioObjectID(kAudioObjectUnknown)
    }

    // MARK: Core Audio plumbing

    private static func address(
        _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func defaultInputDeviceID() -> AudioObjectID {
        var address = Self.address(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &id)
        return id
    }

    /// The AudioObjectID of the input device with this name, if one exists.
    /// Restricted to devices that actually have input channels so an output
    /// device sharing a name can't be matched.
    private func inputDeviceID(named name: String) -> AudioObjectID? {
        for id in allDeviceIDs() where inputChannelCount(id) > 0 && self.name(of: id) == name {
            return id
        }
        return nil
    }

    private func allDeviceIDs() -> [AudioObjectID] {
        var address = Self.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &size) == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private func inputChannelCount(_ id: AudioObjectID) -> Int {
        var address = Self.address(kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, buffer) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(buffer.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private func name(of id: AudioObjectID) -> String? {
        cfStringProperty(id, kAudioObjectPropertyName)
    }

    private func uid(of id: AudioObjectID) -> String? {
        cfStringProperty(id, kAudioDevicePropertyDeviceUID)
    }

    private func cfStringProperty(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = Self.address(selector)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var value: CFString?
        let status = withUnsafeMutablePointer(to: &value) {
            $0.withMemoryRebound(to: UInt8.self, capacity: Int(size)) { raw in
                AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw)
            }
        }
        guard status == noErr else { return nil }
        return value as String?
    }
}
