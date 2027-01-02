import CoreAudio
import Foundation

/// Notes which microphone and speakers the Mac uses, and which apps use them,
/// whenever that changes. It only reads.
///
/// BUSY says nothing about itself, but seems to go by whether any microphone
/// is in use, so that is noted too.
final class SoundWatch: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.example.review.RotaryPreview.watch", qos: .utility)
    private let note: @Sendable (_ kind: String, _ value: String) -> Void
    private var timer: DispatchSourceTimer?
    private var known: [String: String] = [:]

    init(note: @escaping @Sendable (_ kind: String, _ value: String) -> Void) {
        self.note = note
    }

    func start() {
        queue.async { [self] in
            known = [:]
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(50), leeway: .milliseconds(10))
            timer.setEventHandler { [weak self] in self?.look() }
            self.timer?.cancel()
            self.timer = timer
            timer.resume()
        }
    }

    func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
        }
    }

    private func look() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        for (kind, selector, scope) in [
            ("input", kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeInput),
            ("output", kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeOutput),
        ] {
            guard let device = Self.objects(system, selector).first else { continue }
            let rate: Double = Self.value(device, kAudioDevicePropertyNominalSampleRate) ?? 0
            let volume: Float32? = Self.value(device, kAudioDevicePropertyVolumeScalar, scope)
            change(kind, Self.name(device))
            change("\(kind) format", "\(Int(rate)) Hz, volume \(volume.map { String(format: "%.2f", $0) } ?? "unknown")")
        }
        for device in Self.objects(system, kAudioHardwarePropertyDevices) where Self.name(device).hasPrefix("USB") {
            let rate: Double = Self.value(device, kAudioDevicePropertyNominalSampleRate) ?? 0
            let volume: Float32? = Self.value(device, kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput)
            change("adapter format", "\(Int(rate)) Hz, volume \(volume.map { String(format: "%.3f", $0) } ?? "unknown")")
        }
        var (recording, playing) = ([String](), [String]())
        for process in Self.objects(system, kAudioHardwarePropertyProcessObjectList) {
            let name = Self.text(process, kAudioProcessPropertyBundleID) ?? "unknown"
            if Self.value(process, kAudioProcessPropertyIsRunningInput) == UInt32(1) {
                let devices = Self.objects(process, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput)
                recording.append("\(name) (\(devices.map(Self.name).sorted().joined(separator: ", ")))")
            }
            if Self.value(process, kAudioProcessPropertyIsRunningOutput) == UInt32(1) { playing.append(name) }
        }
        change("recording", recording.sorted().joined(separator: "; "))
        change("playing", playing.sorted().joined(separator: "; "))
        change("any microphone in use", recording.isEmpty ? "no" : "yes")
    }

    private func change(_ kind: String, _ value: String) {
        guard known.updateValue(value, forKey: kind) != value else { return }
        note(kind, value)
    }

    // MARK: Core Audio

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope)
        -> AudioObjectPropertyAddress
    {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func objects(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> [AudioObjectID] {
        var (address, size) = (address(selector, scope), UInt32(0))
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &list) == noErr else { return [] }
        return Array(list.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    private static func value<Value: BitwiseCopyable & ExpressibleByIntegerLiteral>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> Value? {
        var (address, value, size) = (address(selector, scope), 0 as Value, UInt32(MemoryLayout<Value>.size))
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func text(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector, kAudioObjectPropertyScopeGlobal)
        var (text, size) = (nil as Unmanaged<CFString>?, UInt32(MemoryLayout<CFString?>.size))
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &text) == noErr else { return nil }
        return text?.takeRetainedValue() as String?
    }

    private static func name(_ device: AudioObjectID) -> String { text(device, kAudioObjectPropertyName) ?? "unknown" }
}
