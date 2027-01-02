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
    private let askForAccess: @Sendable () async -> Bool
    private let openCapture: OpenCapture
    /// Guards everything below it.
    private let lock = NSLock()
    private var session: (any HandsetCapture)?
    private var _state: State = .stopped
    /// Counts starts and stops, so a start that had to wait can tell that it
    /// has been stopped since.
    private var turn = 0

    /// Sets up the capture of the named device, without starting it, or returns
    /// `nil` when there is no such device.
    typealias OpenCapture =
        @Sendable (
            _ name: String, _ delegate: any AVCaptureAudioDataOutputSampleBufferDelegate, _ queue: DispatchQueue
        ) throws -> (any HandsetCapture)?

    public convenience init() {
        self.init(askForAccess: { await Self.requestAccess() }, openCapture: Self.openSession)
    }

    /// For tests, which must not ask for or open a real microphone.
    init(askForAccess: @escaping @Sendable () async -> Bool, openCapture: @escaping OpenCapture) {
        self.askForAccess = askForAccess
        self.openCapture = openCapture
    }

    public var state: State {
        lock.withLock { _state }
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
    /// already running (no-op), and does nothing in a cancelled task. Returns
    /// once the session is configured; the session itself starts on the capture
    /// queue. If `stop` is called at any point before that, it never starts.
    public func start(deviceNamed name: String) async {
        guard let turn = beginTurn() else { return }

        guard await askForAccess() else {
            setState(.unavailable("Microphone access is off for Rotary"), in: turn)
            return
        }
        // The permission prompt can outlast the menu.
        guard isCurrent(turn) else { return }

        let session: any HandsetCapture
        do {
            guard let opened = try openCapture(name, sink, queue) else {
                setState(.unavailable("\(name) isn't available"), in: turn)
                return
            }
            session = opened
        } catch {
            logger.error("meter setup failed: \(error.localizedDescription, privacy: .public)")
            setState(.unavailable("Couldn't open \(name)"), in: turn)
            return
        }

        guard keep(session, in: turn) else { return }
        // startRunning blocks for a few hundred ms; keep it off the main thread.
        queue.async { [weak self] in
            guard let self, isCurrent(turn) else { return }
            session.startRunning()
            // A stop during startRunning has queued its stopRunning behind this.
            setState(session.isRunning ? .running : .unavailable("Couldn't start \(name)"), in: turn)
            logger.notice(
                "metering \(name, privacy: .public): \(session.isRunning ? "running" : "failed", privacy: .public)")
        }
    }

    /// Stops metering, or calls off a start that is still on its way.
    public func stop() {
        let session = lock.withLock {
            turn += 1
            _state = .stopped
            defer { self.session = nil }
            return self.session
        }
        sink.reset()
        guard let session else { return }
        queue.async { session.stopRunning() }
        logger.notice("meter stopped")
    }

    /// Claims the meter for a new start, or returns `nil` when it is already
    /// starting or running, or the task was cancelled.
    private func beginTurn() -> Int? {
        lock.withLock {
            guard !Task.isCancelled else { return nil }
            switch _state {
            case .starting, .running: return nil
            case .stopped, .unavailable: break
            }
            turn += 1
            _state = .starting
            return turn
        }
    }

    private func isCurrent(_ turn: Int) -> Bool {
        lock.withLock { self.turn == turn }
    }

    /// Hands the session to `stop`, unless that has already been called.
    private func keep(_ session: any HandsetCapture, in turn: Int) -> Bool {
        lock.withLock {
            guard self.turn == turn else { return false }
            self.session = session
            return true
        }
    }

    private func setState(_ state: State, in turn: Int) {
        lock.withLock {
            if self.turn == turn { _state = state }
        }
    }

    private static func openSession(
        named name: String, delegate: any AVCaptureAudioDataOutputSampleBufferDelegate, queue: DispatchQueue
    ) throws -> (any HandsetCapture)? {
        guard let device = inputDevice(named: name) else { return nil }
        let session = AVCaptureSession()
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
        output.setSampleBufferDelegate(delegate, queue: queue)
        guard session.canAddOutput(output) else { throw MeterError.cannotAddOutput }
        session.addOutput(output)
        session.commitConfiguration()
        return session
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

/// The part of a capture session the meter drives, so tests can stand in for
/// the microphone.
protocol HandsetCapture: Sendable {
    var isRunning: Bool { get }
    func startRunning()
    func stopRunning()
}

extension AVCaptureSession: HandsetCapture {}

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
        rms > 0 ? normalised(decibels: 20 * log10(rms)) : 0
    }

    /// A 0…1 meter value for a level in dBFS.
    public static func normalised(decibels: Float) -> Float {
        min(max((decibels - floorDecibels) / -floorDecibels, 0), 1)
    }
}
