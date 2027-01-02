import Foundation
import OSLog
import Observation
import RotaryCore

/// Runs the guided test: one thing to do at a time, listening to the adapter
/// throughout, with the results saved at the end.
@Observable
@MainActor
final class TingTest {
    enum Stage: Equatable {
        case notStarted
        /// The microphone may not be used.
        case notAllowed
        /// Waiting for the step to be done.
        case asking
        /// Leaving the Ting alone for a while.
        case resting
        case listening
        case finished
    }

    typealias EarMaker = @Sendable (@escaping AdapterEar.Tap) -> any SoundListening

    let steps: [TingTestStep]
    private(set) var stage = Stage.notStarted
    private(set) var position = 0
    /// How far through the listening or the resting it is, 0...1.
    private(set) var progress = 0.0
    /// Squeezes heard in this step.
    private(set) var squeezes = 0
    private(set) var problem: String?
    /// The last ten seconds, for the picture.
    private(set) var trace: [Float] = []
    private(set) var adapter: AudioDevice?
    private(set) var result: TingTestResult?
    /// Where the results were saved, and whether there is sound among them.
    private(set) var folder: URL?
    private(set) var hasSound = false
    var keepsSound = true

    var step: TingTestStep { steps[position] }
    var isRunning: Bool { stage == .asking || stage == .resting || stage == .listening }

    private enum Press {
        case done, skip, again
    }

    /// What became of a step, or of a part of it.
    private enum Outcome {
        case done, skipped, again
    }

    private let devices: @MainActor () -> [AudioDevice]
    private let library: URL
    private let isPretend: Bool
    private let pause: Duration
    /// Seconds of the clock in a second of resting. Tests are in a hurry.
    private let restScale: Double
    private let recorder = TingRecorder()
    private let ear: any SoundListening
    private let logger = Logger(subsystem: PreviewIdentity.bundleIdentifier, category: "test")

    private var running: Task<Void, Never>?
    private var press: Press?
    private var draft = TingTestResult()
    private var isOpen = false
    private let clock = ContinuousClock()

    private static let soundFolder = "Sound"
    /// Without a sound for this long, the adapter has stopped listening.
    private static let patience: Duration = .seconds(3)
    static let library = PreviewIdentity.support.appending(path: "Ting tests", directoryHint: .isDirectory)

    init(
        steps: [TingTestStep] = TingTestStep.all,
        devices: @escaping @MainActor () -> [AudioDevice] = AudioDeviceList.devices,
        ear: EarMaker = { AdapterEar(tap: $0) }, library: URL = TingTest.library, isPretend: Bool = false,
        pause: Duration = .milliseconds(100), restScale: Double = 1
    ) {
        self.steps = steps
        self.devices = devices
        self.library = library
        self.isPretend = isPretend
        self.pause = pause
        self.restScale = restScale
        self.ear = ear { [recorder] samples, channels, sampleRate in recorder.add(samples, channels, sampleRate) }
    }

    // MARK: What the person does

    func start() {
        let former = running
        stop()
        result = nil
        folder = nil
        hasSound = false
        position = 0
        running = Task { [weak self] in
            // The last test may still be opening the adapter.
            await former?.value
            await self?.run()
        }
    }

    /// The step has been done or, while waiting for the adapter, it is in and
    /// nothing happened.
    func done() { press = .done }
    func skip() { press = .skip }
    func again() { press = .again }

    func stop() {
        running?.cancel()
        ear.stop()
        trace = []
        problem = nil
        stage = .notStarted
    }

    /// Throws away the sound that was kept, and leaves the numbers.
    func deleteSound() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: Self.soundFolder))
        hasSound = false
    }

    // MARK: Running

    private func run() async {
        // However it ends, the microphone goes off.
        defer { ear.stop() }
        guard !Task.isCancelled else { return }
        let isAllowed = await ear.requestAccess()
        guard !Task.isCancelled else { return }
        guard isAllowed else {
            stage = .notAllowed
            return
        }
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Testing the Ting")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        draft = TingTestResult(isPretend: isPretend)
        adapter = nil
        isOpen = false
        let name = DateFormatter()
        name.locale = Locale(identifier: "en_US_POSIX")
        name.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let folder = library.appending(path: name.string(from: .now), directoryHint: .isDirectory)

        let start = clock.now
        for index in steps.indices where !draft.isOver(before: steps[index]) {
            position = index
            var outcome: Outcome
            repeat {
                logger.notice("step \(self.step.id, privacy: .public)")
                let startedAt = Double((clock.now - start) / .seconds(1))
                outcome = await perform(step)
                guard !Task.isCancelled else { return }
                if outcome == .done { keep(step, startedAt: startedAt, in: folder) }
            } while outcome == .again
        }
        draft.learn()
        do {
            try TingTestReport(result: draft).save(in: folder)
            self.folder = folder
        } catch {
            logger.error("could not save the results: \(error.localizedDescription, privacy: .public)")
            problem = "The results couldn’t be saved: \(error.localizedDescription)"
        }
        result = draft
        trace = []
        stage = .finished
    }

    private func perform(_ step: TingTestStep) async -> Outcome {
        press = nil
        problem = nil
        squeezes = 0
        progress = 0
        recorder.begin()
        stage = .asking

        var outcome = await waitUntilDone(step)
        if outcome == .done, step.rest > 0 { outcome = await rest(step.rest) }
        guard outcome == .done, step.listening != .nothing, await canHear() else { return outcome }
        // Opening the adapter takes a moment, and the test can be stopped in it.
        return Task.isCancelled ? .skipped : await listen(step)
    }

    /// The person or the Mac says when a step has been done.
    private func waitUntilDone(_ step: TingTestStep) async -> Outcome {
        while true {
            switch step.start {
            case .now:
                return .done
            case .adapterLeaves:
                if find(adapter) == nil { return .done }
            case .adapterArrives:
                if await adapterArrived(isSure: press == .done) || press == .done { return .done }
            case .button:
                guard press == .done else { break }
                if position == 0, let left = TingAdapter.find(in: devices()) {
                    // Nothing can be seen arriving that never left.
                    problem = "Your Mac still sees “\(left.name)”. Unplug it to carry on."
                    press = nil
                    break
                }
                // Some adapters only show up with something in them.
                if adapter == nil, step.side == .pluggedIn, await adapterArrived(isSure: true) {
                    draft.appearsWithTing = true
                }
                return .done
            }
            let outcome = await turn(step)
            if outcome != .done { return outcome }
        }
    }

    private func rest(_ seconds: Double) async -> Outcome {
        stage = .resting
        let start = clock.now
        while progress < 1 {
            let outcome = await turn(step)
            if outcome != .done { return outcome }
            progress = min(Double((clock.now - start) / .seconds(1)) / (seconds * restScale), 1)
        }
        progress = 0
        recorder.begin()
        return .done
    }

    private func listen(_ step: TingTestStep) async -> Outcome {
        press = nil
        stage = .listening
        recorder.listen(keepingSound: keepsSound)
        var last = (count: -1, at: clock.now)
        var end: Int?
        while true {
            let outcome = await turn(step)
            if outcome != .done { return outcome }
            let heard = recorder.current.heard
            if heard.count != last.count {
                last = (heard.count, clock.now)
                problem = nil
            } else if clock.now - last.at > Self.patience {
                problem = "No sound is coming from the adapter. Take it out of your Mac and put it back."
                if press == .done { return .done }
            }
            switch step.listening {
            case .nothing: return .done
            case .quiet(let seconds):
                progress = min(Double(heard.count) / (seconds * Double(SoundLevels.stepsPerSecond)), 1)
                if progress >= 1 { return .done }
            case .squeezes(let count):
                squeezes = SqueezeCheck.squeezes(in: heard).count
                progress = min(Double(squeezes) / Double(count), 1)
                // Let the last one die away before judging it.
                if press == .done, end == nil { end = heard.count + 150 }
                if squeezes >= count || heard.count >= end ?? .max { return .done }
            }
        }
    }

    /// Waits a moment, then looks at the picture, the buttons and the adapter.
    /// - Returns: `.done` to carry on with the step.
    private func turn(_ step: TingTestStep) async -> Outcome {
        try? await Task.sleep(for: pause)
        if Task.isCancelled || press == .skip { return .skipped }
        trace = recorder.current.levels.suffix(10 * SoundLevels.stepsPerSecond)
        if press == .again { return .again }
        // Pulling out the wrong plug is easily done.
        guard let missing = adapter, step.start != .adapterLeaves, !draft.appearsWithTing, find(missing) == nil else {
            return .done
        }
        problem = "That was the adapter. Put it back in your Mac."
        close()
        while find(missing) == nil {
            try? await Task.sleep(for: pause)
            if Task.isCancelled || press == .skip { return .skipped }
        }
        _ = await canHear()
        return .again
    }

    // MARK: The adapter

    /// The same adapter, or the same model in another port.
    private func find(_ adapter: AudioDevice?) -> AudioDevice? {
        guard let adapter else { return nil }
        return devices().filter { $0.model == adapter.model && $0.name == adapter.name }
            .max { $0.inputChannels < $1.inputChannels }
    }

    private var newDevices: [AudioDevice] {
        let known = Set(draft.before.map(\.uid))
        return devices().filter { !known.contains($0.uid) && $0.name != PopPhoneIdentifier.audioDeviceName }
    }

    /// Looks for a device that wasn't there at the start, and opens it.
    /// - Parameter isSure: Somebody says it is in, so it can be something other
    ///   than a USB device too. Headphones and phones come and go by themselves.
    private func adapterArrived(isSure: Bool) async -> Bool {
        guard newDevices.contains(where: { $0.isUSB || isSure }) else { return false }
        // Some arrive in two halves, one for each direction of sound.
        try? await Task.sleep(for: pause * 12)
        let new = newDevices.filter { $0.isUSB || isSure }
        let best = new.max { ($0.isUSB ? 1 : 0, $0.inputChannels) < ($1.isUSB ? 1 : 0, $1.inputChannels) }
        guard let found = TingAdapter.find(in: new) ?? best else { return false }
        logger.notice("the adapter is \(found.name, privacy: .public)")
        adapter = found
        _ = await canHear()
        return true
    }

    /// Whether the adapter is open and has a microphone, opening it if need
    /// be. Some only gain one when something is plugged into them.
    private func canHear() async -> Bool {
        guard let now = find(adapter) else { return false }
        if now.inputChannels >= draft.adapter?.inputChannels ?? 0 { draft.adapter = now }
        guard now.inputChannels > 0 else {
            close()
            return false
        }
        if !isOpen {
            isOpen = await ear.start(now)
            draft.couldNotOpen = !isOpen
        }
        return isOpen
    }

    private func close() {
        ear.stop()
        isOpen = false
    }

    // MARK: Keeping what was heard

    private func keep(_ step: TingTestStep, startedAt: Double, in folder: URL) {
        if step == steps.first { draft.before = devices() }
        draft.seen.append(
            TingTestSighting(step: step.id, title: step.title, side: step.side, devices: newDevices))
        let recording = recorder.current
        if step.listening != .nothing, isOpen, !recording.levels.isEmpty {
            let squeezes = SqueezeCheck.squeezes(in: recording.levels)
            draft.records.append(
                TingTestRecord(
                    step: step.id, title: step.title, startedAt: startedAt, levels: recording.levels,
                    otherLevels: recording.otherLevels, listenedFrom: recording.listenedFrom,
                    prints: recording.prints, restingLevel: SoundLevels.restingLevel(of: recording.heard),
                    squeezes: squeezes.count { $0.lowerBound >= recording.listenedFrom },
                    earlierSqueezes: squeezes.count { $0.lowerBound < recording.listenedFrom },
                    clip: keepsSound ? keepSound(of: step, in: folder) : nil))
        }
        // Saved as it goes, so stopping half way loses nothing.
        try? TingTestReport(result: draft).save(in: folder)
    }

    /// - Returns: The name of the file it is in.
    private func keepSound(of step: TingTestStep, in folder: URL) -> String? {
        let clip = recorder.currentClip
        let sounds = folder.appending(path: Self.soundFolder, directoryHint: .isDirectory)
        let name = String(format: "%02d ", position + 1) + step.id + ".wav"
        do {
            try FileManager.default.createDirectory(at: sounds, withIntermediateDirectories: true)
            try SoundClip.write(
                clip.samples, channels: clip.channels, sampleRate: clip.sampleRate, to: sounds.appending(path: name))
            hasSound = true
            return name
        } catch {
            logger.error("could not keep the sound: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

extension TingTestResult {
    /// Whether what has been found out makes a later step pointless.
    fileprivate func isOver(before step: TingTestStep) -> Bool {
        // Until the Ting has been in there is still a chance of an adapter.
        if ["adapter-out", "empty-1", "ting-1"].contains(step.id) { return appearsWithTing }
        guard let adapter, adapter.inputChannels > 0, !couldNotOpen else { return true }
        // With no adapter to be left behind there is nothing to pull out.
        return appearsWithTing && step.side != nil && step.id != "released"
    }
}
