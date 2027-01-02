import CoreAudio
import Foundation
import OSLog
import os

/// Plays the radio's clicks. `RadioSpeaker` is the real one.
@MainActor
public protocol RadioPlaying: AnyObject {
    /// Whether to stand ready. Starting the Mac's speakers takes too long to do
    /// it at each squeeze, and keeps them awake, so only do this while a Ting
    /// is there.
    var isReady: Bool { get set }
    func play(_ click: RadioClick, as sound: RadioSound)
    /// Returns once the last click is over. One that takes too long is dropped,
    /// so nothing sounds after this.
    func fallSilent() async
}

/// Plays them on whatever the Mac plays sound on, but never into the Ting.
@MainActor
public final class RadioSpeaker: RadioPlaying {
    public var isReady = false {
        didSet {
            guard isReady != oldValue else { return }
            observation = isReady ? system.observe { [weak self] in self?.follow() } : nil
            if isReady { follow() } else { engine.stop() }
        }
    }

    private let system: SoundSystem
    private var observation: SoundSystem.Observation?
    private let engine = RadioEngine()
    /// Clicks so far, and how many of them are over.
    private var clicks = (played: 0, over: 0)
    /// How long to wait for one. Speakers that were asleep take a third of a
    /// second to start, which is too long to keep somebody from talking.
    static let patience: Duration = .milliseconds(200)

    public init(system: SoundSystem = .shared) {
        self.system = system
    }

    public func play(_ click: RadioClick, as sound: RadioSound) {
        guard let device = Self.output(system.current(.output), among: system.devices) else { return }
        clicks.played += 1
        engine.play(Clip(sound: sound, click: click), on: device.object, staysReady: isReady) { [weak self, number = clicks.played] in
            Task { @MainActor in
                guard let self else { return }
                self.clicks.over = max(self.clicks.over, number)
            }
        }
    }

    public func fallSilent() async {
        let clock = ContinuousClock()
        let latest = clock.now + Self.patience
        while clicks.over < clicks.played, clock.now < latest, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(4))
        }
        if clicks.over < clicks.played { engine.hush() }
    }

    private func follow() {
        guard let device = Self.output(system.current(.output), among: system.devices) else { return engine.stop() }
        engine.start(on: device.object)
    }

    /// Where to play. What goes out to the Ting's adapter or the phone could end
    /// up in what they hear, so then it is the Mac's own speakers.
    nonisolated static func output(_ current: String?, among devices: [AudioDevice]) -> AudioDevice? {
        let ears = [TingAdapter.find(in: devices)?.name, PopPhoneIdentifier.audioDeviceName]
        if let chosen = devices.first(where: { $0.uid == current && $0.has(.output) }), !ears.contains(chosen.name) {
            return chosen
        }
        return devices.first { $0.uid == "BuiltInSpeakerDevice" }
    }
}

private struct Clip: Hashable {
    let sound: RadioSound
    let click: RadioClick
}

/// Plays straight into the sound device, on a queue of its own: Core Audio
/// takes its time.
///
/// `AVAudioEngine` makes a hidden sound device for this. When that goes, the
/// app's main thread can stand still for a third of a second.
private final class RadioEngine: @unchecked Sendable {
    /// A click on its way out. It is read where the sound is made.
    private struct Voice {
        let samples: [Float]
        var place = 0
        let done: @Sendable () -> Void
    }

    private let queue = DispatchQueue(label: "org.example.review.Rotary.radio", qos: .userInteractive)
    private let logger = Logger(subsystem: "org.example.review.Rotary", category: "radio")
    private let voice = OSAllocatedUnfairLock<Voice?>(initialState: nil)

    // Touched only on `queue`.
    private var output: (device: AudioObjectID, process: AudioDeviceIOProcID, rateListener: AudioObjectPropertyListenerBlock)?
    private var sampleRate = 0.0
    /// The clips so far, at that rate.
    private var clips: [Clip: [Float]] = [:]
    /// Counts the clicks, so that only the last one ends a sample.
    private var played = 0

    private static let rate = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    func start(on device: AudioObjectID) {
        queue.async { [self] in run(on: device) }
    }

    func stop() {
        queue.async { [self] in close() }
    }

    /// Stops the click that sounds, or is about to.
    func hush() {
        queue.async { [self] in replaceVoice(with: nil) }
    }

    /// - Parameter done: Called once it has been heard, or can't be.
    func play(
        _ clip: Clip, on device: AudioObjectID, staysReady: Bool, done: @escaping @Sendable () -> Void
    ) {
        queue.async { [self] in
            run(on: device)
            guard output != nil else { return done() }
            let samples = clips[clip] ?? clip.sound.samples(clip.click, sampleRate: sampleRate)
            clips[clip] = samples
            replaceVoice(with: Voice(samples: samples, done: done))
            played += 1
            guard !staysReady else { return }
            // Only a sample: be quiet again afterwards.
            queue.asyncAfter(deadline: .now() + 1) { [weak self, played] in
                if let self, played == self.played { close() }
            }
        }
    }

    private func replaceVoice(with new: Voice?) {
        let old = voice.withLock { voice in
            defer { voice = new }
            return voice
        }
        old?.done()
    }

    private func run(on device: AudioObjectID) {
        if output?.device == device { return }
        close()
        var address = Self.rate
        var sampleRate = 0.0
        var size = UInt32(MemoryLayout<Double>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &sampleRate) == noErr, sampleRate > 0 else {
            return logger.error("no radio sound: no sample rate")
        }
        if sampleRate != self.sampleRate { (self.sampleRate, clips) = (sampleRate, [:]) }
        var process: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&process, device, nil) { [voice, queue] _, _, _, buffers, time in
            Self.fill(UnsafeMutableAudioBufferListPointer(buffers), at: time.pointee, from: voice, sampleRate, queue)
        }
        guard status == noErr, let process else { return logger.error("no radio sound: \(status)") }
        guard AudioDeviceStart(device, process) == noErr else {
            AudioDeviceDestroyIOProcID(device, process)
            return logger.error("no radio sound: it won't start")
        }
        // The clips are made for one rate.
        let rateListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, output?.device == device else { return }
            close()
            run(on: device)
        }
        AudioObjectAddPropertyListenerBlock(device, &address, queue, rateListener)
        output = (device, process, rateListener)
    }

    private func close() {
        guard let output else { return }
        self.output = nil
        var address = Self.rate
        AudioObjectRemovePropertyListenerBlock(output.device, &address, queue, output.rateListener)
        AudioDeviceStop(output.device, output.process)
        AudioDeviceDestroyIOProcID(output.device, output.process)
        replaceVoice(with: nil)
    }

    /// Runs where the sound is made. macOS has already filled it with silence.
    private static func fill(
        _ buffers: UnsafeMutableAudioBufferListPointer, at time: AudioTimeStamp,
        from voice: OSAllocatedUnfairLock<Voice?>, _ sampleRate: Double, _ queue: DispatchQueue
    ) {
        // Never waits: the click then begins a moment later.
        _ = voice.withLockIfAvailableUnchecked { voice in
            guard var current = voice else { return }
            var written = 0
            for buffer in buffers {
                let channels = Int(buffer.mNumberChannels)
                guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let frames = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
                written = min(frames, current.samples.count - current.place)
                for frame in 0..<written {
                    for channel in 0..<channels { data[frame * channels + channel] = current.samples[current.place + frame] }
                }
            }
            current.place += written
            guard written > 0, current.place >= current.samples.count else { return voice = written > 0 ? current : nil }
            voice = nil
            // It is heard when its turn comes, and speakers add a little.
            let end = AudioConvertHostTimeToNanos(time.mHostTime) + UInt64((Double(written) / sampleRate + 0.005) * 1e9)
            queue.asyncAfter(deadline: DispatchTime(uptimeNanoseconds: end), execute: current.done)
        }
    }
}
