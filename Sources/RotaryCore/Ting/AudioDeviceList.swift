import CoreAudio
import Foundation

/// The Mac's sound devices. It only reads the list and never opens a device.
public enum AudioDeviceList {
    /// Those that are known of now. It never keeps anybody waiting.
    public static func devices() -> [AudioDevice] { SoundSystem.shared.devices }

    static func identifier(of object: AudioObjectID) -> String? {
        object.string(kAudioDevicePropertyDeviceUID)
    }

    static func object(of identifier: String) -> AudioObjectID? {
        AudioObjectID(kAudioObjectSystemObject)
            .values(kAudioHardwarePropertyDevices, of: AudioObjectID(kAudioObjectUnknown))
            .first { self.identifier(of: $0) == identifier }
    }

    /// Asks macOS, which can take its time: see `SoundSystem`.
    static func read() -> [AudioDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        return system.values(kAudioHardwarePropertyDevices, of: AudioObjectID(kAudioObjectUnknown)).map { object in
            AudioDevice(
                object: object,
                uid: object.string(kAudioDevicePropertyDeviceUID) ?? "",
                name: object.string(kAudioObjectPropertyName) ?? "",
                model: object.string(kAudioDevicePropertyModelUID) ?? "",
                isUSB: object.value(kAudioDevicePropertyTransportType, or: UInt32(0)) == kAudioDeviceTransportTypeUSB,
                inputChannels: object.channels(kAudioDevicePropertyScopeInput),
                outputChannels: object.channels(kAudioDevicePropertyScopeOutput),
                sampleRate: object.value(kAudioDevicePropertyNominalSampleRate, or: Float64(0)) ?? 0,
                inputVolume: object.value(
                    kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, or: Float32(0))
                    ?? object.value(
                        kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeInput, element: 1, or: Float32(0)),
                isJackConnected: object.value(
                    kAudioDevicePropertyJackIsConnected, kAudioDevicePropertyScopeInput, or: UInt32(0)
                ).map { $0 != 0 })
        }
    }
}

extension AudioObjectID {
    static func address(
        _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    /// One plain value, or `nil` when the object has no such property.
    func value<Value: BitwiseCopyable>(
        _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, or blank: Value
    ) -> Value? {
        var address = Self.address(selector, scope, element: element)
        var value = blank
        var size = UInt32(MemoryLayout<Value>.size)
        guard AudioObjectHasProperty(self, &address),
            AudioObjectGetPropertyData(self, &address, 0, nil, &size, &value) == noErr
        else { return nil }
        return value
    }

    func values<Value: BitwiseCopyable>(
        _ selector: AudioObjectPropertySelector, of blank: Value
    ) -> [Value] {
        var address = Self.address(selector)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size) == noErr else { return [] }
        var values = [Value](repeating: blank, count: Int(size) / MemoryLayout<Value>.stride)
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &values) == noErr else { return [] }
        return Array(values.prefix(Int(size) / MemoryLayout<Value>.stride))
    }

    func string(_ selector: AudioObjectPropertySelector) -> String? {
        var address = Self.address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    fileprivate func channels(_ scope: AudioObjectPropertyScope) -> Int {
        var address = Self.address(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, buffer) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(buffer.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}
