import CoreAudio
import Foundation
import OSLog

/// Listens to one sound device and keeps only how loud and how low or high it
/// was. While it runs, macOS shows the orange microphone dot.
public final class AdapterEar: SoundListening, @unchecked Sendable {
    /// Is given the sound as it arrives, its channels taking turns. For a
    /// guided test that keeps it; Rotary itself never does.
    public typealias Tap = @Sendable (_ samples: [Float], _ channels: Int, _ sampleRate: Double) -> Void

    private let logger = Logger(subsystem: "org.example.review.Rotary", category: "ting")
    private let queue = DispatchQueue(label: "org.example.review.Rotary.ting")
    private let tap: Tap?
    private let alarm = SoundAlarm()

    private let lock = NSLock()
    private var sound: HeardSound
    /// What `sound` was made for.
    private var soundRate = 48000.0
    /// Counts the times it was started or stopped, so that sound from before
    /// isn't taken for new.
    private var turn = 0
    private let takesPrints: Bool

    // Touched only on `queue`.
    private var input: (device: AudioObjectID, process: AudioDeviceIOProcID, rateListener: AudioObjectPropertyListenerBlock)?
    private var sampleRate = 48000.0

    /// - Parameter takesPrints: Whether what silence sounds like matters too.
    public init(tap: Tap? = nil, takesPrints: Bool = true) {
        self.tap = tap
        self.takesPrints = takesPrints
        sound = HeardSound(takesPrints: takesPrints)
    }

    deinit { close() }

    public var heard: HeardSound {
        lock.withLock { sound }
    }

    public func forget() {
        lock.withLock { sound.forget() }
    }

    public func wait(atMost time: Duration) async { await alarm.wait(atMost: time) }

    public func requestAccess() async -> Bool {
        await HandsetLevelMeter.requestAccess()
    }

    public func start(_ device: AudioDevice) async -> Bool {
        stop()
        let rate = device.sampleRate > 0 ? device.sampleRate : 48000
        let turn = lock.withLock {
            sound = HeardSound(sampleRate: rate, takesPrints: takesPrints)
            soundRate = rate
            return turn
        }
        // A device that has only just arrived can take a moment to be ready.
        for attempt in 0..<10 {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(200)) }
            guard !Task.isCancelled else { break }
            let hasOpened = await withCheckedContinuation { done in
                queue.async { done.resume(returning: self.open(device.object, rate, turn)) }
            }
            guard hasOpened else { continue }
            logger.notice("listening to \(device.name, privacy: .public)")
            return true
        }
        logger.notice("could not open \(device.name, privacy: .public)")
        return false
    }

    public func stop() {
        lock.withLock { turn += 1 }
        queue.async { self.close() }
    }

    // MARK: The device

    /// An `AVCaptureSession` could do this too, but needs about fifteen times
    /// the work from the Mac, all day long.
    private func open(_ device: AudioObjectID, _ rate: Double, _ turn: Int) -> Bool {
        close()
        guard device != kAudioObjectUnknown else { return false }
        sampleRate = rate
        var process: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&process, device, nil) { [weak self, queue] _, input, _, _, _ in
            // Runs where the sound arrives, so it only takes a copy.
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let buffer = buffers.first, let data = buffer.mData, buffer.mNumberChannels > 0 else { return }
            let samples = Array(
                UnsafeBufferPointer(
                    start: data.assumingMemoryBound(to: Float.self),
                    count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size))
            let channels = Int(buffer.mNumberChannels)
            queue.async { [weak self] in
                guard let self, self.lock.withLock({ self.turn == turn }) else { return }
                self.take(samples, channels: channels, sampleRate: self.sampleRate)
            }
        }
        guard status == noErr, let process else { return false }
        Self.leaveOutputAlone(of: device, process)
        let rateListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, input?.device == device, let rate = Self.sampleRate(of: device) else { return }
            sampleRate = rate
        }
        var address = Self.rate
        AudioObjectAddPropertyListenerBlock(device, &address, queue, rateListener)
        input = (device, process, rateListener)
        guard AudioDeviceStart(device, process) == noErr else {
            close()
            return false
        }
        // It may have changed since the device was listed.
        sampleRate = Self.sampleRate(of: device) ?? rate
        return true
    }

    private func close() {
        guard let input else { return }
        self.input = nil
        var address = Self.rate
        AudioObjectRemovePropertyListenerBlock(input.device, &address, queue, input.rateListener)
        AudioDeviceStop(input.device, input.process)
        AudioDeviceDestroyIOProcID(input.device, input.process)
        logger.notice("stopped listening")
    }

    private static let rate = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    private static func sampleRate(of device: AudioObjectID) -> Double? {
        var (address, rate, size) = (rate, 0.0, UInt32(MemoryLayout<Double>.size))
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr, rate > 0 else { return nil }
        return rate
    }

    /// An adapter plays sound too. Left as it is, listening would start that
    /// half as well, only to play silence into the Ting.
    private static func leaveOutputAlone(of device: AudioObjectID, _ process: AudioDeviceIOProcID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyIOProcStreamUsage, mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
            let first = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn),
            let count = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mNumberStreams), Int(size) > first
        else { return }
        let usage = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 8)
        defer { usage.deallocate() }
        usage.storeBytes(of: unsafeBitCast(process, to: UnsafeMutableRawPointer.self), as: UnsafeMutableRawPointer.self)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, usage) == noErr else { return }
        let streams = min(Int(usage.load(fromByteOffset: count, as: UInt32.self)), (Int(size) - first) / 4)
        for stream in 0..<streams { usage.storeBytes(of: 0, toByteOffset: first + stream * 4, as: UInt32.self) }
        AudioObjectSetPropertyData(device, &address, 0, nil, size, usage)
    }

    // MARK: Sound arriving

    /// - Parameter samples: The channels taking turns. The first is heard.
    func take(_ samples: [Float], channels: Int, sampleRate: Double) {
        let first = channels == 1 ? samples : stride(from: 0, to: samples.count, by: channels).map { samples[$0] }
        let hiss = lock.withLock {
            if sampleRate != soundRate {
                soundRate = sampleRate
                sound = HeardSound(sampleRate: sampleRate, takesPrints: takesPrints)
            }
            let new = sound.add(first)
            return Array(sound.hiss.suffix(new))
        }
        alarm.hear(hiss)
        tap?(samples, channels, sampleRate)
    }
}
