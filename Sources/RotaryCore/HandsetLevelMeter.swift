@preconcurrency import AVFoundation
import Accelerate
import Foundation
import OSLog

/// Live input level of one named audio device — the POP Phone — independent of
/// whatever the system default mic is. Opens an `AVCaptureSession` on that
/// device alone and reduces each buffer to an RMS level in dBFS.
///
/// This is the one part of Rotary that actually pulls audio, so it is the one
/// part that needs microphone permission. Run it only while the menu is open:
/// stopped, it costs nothing and the orange mic indicator goes out.
///
/// Reads are lock-free for the view: `currentLevel` returns the latest sample
/// the capture queue stored, so a `TimelineView` can poll it at display rate
/// without a main-thread hop per audio buffer.
public final class HandsetLevelMeter: @unchecked Sendable {
    public enum State: Equatable, Sendable {
        case stopped
        case starting
        case running
        /// Microphone access denied, or no such device.
        case unavailable(String)
    }

    private let logger = Logger(subsystem: "org.example.review.Rotary", category: "meter")
    private let queue = DispatchQueue(label: "org.example.review.Rotary.meter")
    private let sink = LevelSink()
    private var session: AVCaptureSession?
    private let stateLock = NSLock()
    private var _state: State = .stopped

    public init() {}

    public var state: State {
        stateLock.withLock { _state }
    }

    /// The most recent level, 0…1, normalised from dBFS with a −50 dB floor.
    public var currentLevel: Float {
        sink.level
    }

    /// The most recent raw level in dBFS (−∞ for silence), for diagnostics.
    public var currentDecibels: Float {
        let rms = sink.rms
        return rms > 0 ? 20 * log10(rms) : -.infinity
    }

    /// Whether the microphone can be used, prompting the user the first time.
    public static func requestAccess() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    /// Starts metering the input device with this name. Safe to call while
    /// already running (no-op). Returns once the session is configured; the
    /// session itself starts on the capture queue.
    public func start(deviceNamed name: String) async {
        guard state == .stopped || { if case .unavailable = state { return true } else { return false } }() else {
            return
        }
        setState(.starting)

        guard await Self.requestAccess() else {
            setState(.unavailable("Microphone access is off for Rotary"))
            return
        }
        guard let device = Self.inputDevice(named: name) else {
            setState(.unavailable("\(name) isn't available"))
            return
        }

        let session = AVCaptureSession()
        do {
            session.beginConfiguration()
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { throw MeterError.cannotAddInput }
            session.addInput(input)
            let output = AVCaptureAudioDataOutput()
            output.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsNonInterleaved: false,
            ]
            output.setSampleBufferDelegate(sink, queue: queue)
            guard session.canAddOutput(output) else { throw MeterError.cannotAddOutput }
            session.addOutput(output)
            session.commitConfiguration()
        } catch {
            logger.error("meter setup failed: \(error.localizedDescription, privacy: .public)")
            setState(.unavailable("Couldn't open \(name)"))
            return
        }

        self.session = session
        // startRunning blocks for a few hundred ms; keep it off the main thread.
        queue.async { [weak self] in
            session.startRunning()
            self?.setState(session.isRunning ? .running : .unavailable("Couldn't start \(name)"))
            self?.logger.notice(
                "metering \(name, privacy: .public): \(session.isRunning ? "running" : "failed", privacy: .public)")
        }
    }

    public func stop() {
        guard let session else { return }
        self.session = nil
        queue.async { session.stopRunning() }
        sink.reset()
        setState(.stopped)
        logger.notice("meter stopped")
    }

    private func setState(_ state: State) {
        stateLock.withLock { _state = state }
    }

    private static func inputDevice(named name: String) -> AVCaptureDevice? {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices.first { $0.localizedName == name }
    }

    private enum MeterError: Error {
        case cannotAddInput, cannotAddOutput
    }
}

/// Receives capture buffers on the meter queue and keeps the latest level.
private final class LevelSink: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _level: Float = 0
    private var _rms: Float = 0

    var level: Float {
        lock.withLock { _level }
    }

    var rms: Float {
        lock.withLock { _rms }
    }

    func reset() {
        lock.withLock {
            _level = 0
            _rms = 0
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard let rms = Self.rms(of: sampleBuffer) else { return }
        let normalised = AudioLevelScale.normalised(rms: rms)
        lock.withLock {
            _level = normalised
            _rms = rms
        }
    }

    /// Root-mean-square of every float sample in the buffer, via vDSP.
    private static func rms(of sampleBuffer: CMSampleBuffer) -> Float? {
        var blockBuffer: CMBlockBuffer?
        var list = AudioBufferList()
        var listSize = 0
        guard
            CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
                sampleBuffer, bufferListSizeNeededOut: &listSize, bufferListOut: &list,
                bufferListSize: MemoryLayout<AudioBufferList>.size, blockBufferAllocator: nil,
                blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &blockBuffer) == noErr,
            let data = list.mBuffers.mData, list.mBuffers.mDataByteSize > 0
        else { return nil }
        let count = Int(list.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        let samples = data.assumingMemoryBound(to: Float.self)
        var result: Float = 0
        vDSP_rmsqv(samples, 1, &result, vDSP_Length(count))
        return result
    }
}

/// dBFS ↔ meter mapping, so the bar's floor and ceiling live in one place.
public enum AudioLevelScale {
    /// Levels at or below this read as silence. −50 dB sits just above a quiet
    /// room; speech peaks land around −20…−5 dB.
    public static let floorDecibels: Float = -50

    /// A 0…1 meter value for an RMS amplitude (0…1).
    public static func normalised(rms: Float) -> Float {
        guard rms > 0 else { return 0 }
        let decibels = 20 * log10(rms)
        return min(max((decibels - floorDecibels) / -floorDecibels, 0), 1)
    }
}
