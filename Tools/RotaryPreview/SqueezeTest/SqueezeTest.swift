import Foundation
import Observation
import OSLog

/// Says when to squeeze and let go, while Rotary goes on as it always does, and
/// writes down both.
@Observable
@MainActor
final class SqueezeTest {
    enum Stage: Equatable {
        case notStarted
        /// The person starts some music, or skips what needs it.
        case music
        case leadIn, moving, review
        case finished
    }

    struct Outcome: Equatable, Identifiable {
        let id: String
        let title: String
        let asked: Int
        var heard: Int
        /// The longest that Rotary took to hear one, in seconds.
        var slowest: Double?
        var wentWrong = false
        var isSkipped = false
    }

    let steps: [SqueezeTestStep]
    private(set) var stage = Stage.notStarted
    private(set) var position = 0
    /// What to do now, and what comes next in how many seconds.
    private(set) var move: SqueezeTestStep.Move?
    private(set) var next: (move: SqueezeTestStep.Move?, seconds: Int)?
    private(set) var isHeard = false
    private(set) var outcomes: [Outcome] = []
    private(set) var problem: String?
    private(set) var folder: URL?
    /// Whether the step on screen was marked.
    private(set) var isWrong = false

    var step: SqueezeTestStep { steps[position] }
    var isRunning: Bool { ![.notStarted, .finished].contains(stage) }

    /// Rotary begins afresh as the test does, so that it can be replayed.
    var restart: (@MainActor () async -> Void)?
    /// What keeps the test from starting, in words to show.
    var obstacle: (@MainActor () -> String?)?
    /// What to write down about Rotary's settings.
    var settings: (@MainActor () -> String)?

    static let library = PreviewIdentity.support.appending(path: "Squeeze tests", directoryHint: .isDirectory)

    private enum Press { case again, skip, go }

    private let tape: SqueezeTape
    private let watch: SoundWatch?
    private let library: URL
    /// Seconds of the clock in a second of the test. Tests are in a hurry.
    private let scale: Double
    private let clock = ContinuousClock()
    private var press: Press?
    private var running: Task<Void, Never>?
    /// When squeezes were asked for and heard in this step.
    private var asked: [ContinuousClock.Instant] = []
    private var heard: [ContinuousClock.Instant] = []
    private var skipsMusic = false

    init(
        steps: [SqueezeTestStep] = SqueezeTestStep.all, tape: SqueezeTape, library: URL = SqueezeTest.library,
        watchesSound: Bool = true, scale: Double = 1
    ) {
        self.steps = steps
        self.tape = tape
        self.library = library
        self.scale = scale
        watch = watchesSound ? SoundWatch { [tape] in tape.note($0, $1) } : nil
    }

    // MARK: What the person does

    func start() {
        guard !isRunning else { return }
        problem = obstacle?()
        guard problem == nil else { return }
        let name = DateFormatter()
        name.locale = Locale(identifier: "en_US_POSIX")
        name.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let folder = library.appending(path: name.string(from: .now), directoryHint: .isDirectory)
        do {
            try tape.begin(in: folder)
        } catch {
            problem = "The recording couldn’t be saved: \(error.localizedDescription)"
            return
        }
        self.folder = folder
        (outcomes, position, skipsMusic, isHeard) = ([], 0, false, false)
        stage = .leadIn
        tape.note("test", "begins, \(PreviewIdentity.build ?? "unknown build")")
        settings.map { tape.note("settings", $0()) }
        watch?.start()
        running = Task { [weak self] in await self?.run() }
    }

    /// Marks the step on screen, or takes that back.
    func markWrong() {
        guard isRunning, stage != .music else { return }
        isWrong.toggle()
        tape.note("person", isWrong ? "that went wrong" : "it was fine after all")
        if stage == .review, let last = outcomes.indices.last { outcomes[last].wentWrong = isWrong }
    }

    func again() { press = .again }
    func skip() { press = .skip }
    func musicIsPlaying() { press = .go }

    /// Stops here and keeps what there is.
    func finish() {
        guard isRunning else { return }
        running?.cancel()
        tape.note("test", "stopped early")
        end()
    }

    func close() {
        finish()
        stage = .notStarted
        problem = nil
    }

    // MARK: What Rotary heard

    func handle(isSqueezed: Bool) {
        guard isRunning else { return }
        isHeard = isSqueezed
        if isSqueezed { heard.append(clock.now) }
    }

    // MARK: Running

    private func run() async {
        await restart?()
        while position < steps.count, !Task.isCancelled {
            if step.needsMusic, !steps[..<position].contains(where: \.needsMusic) {
                await askForMusic()
                guard !Task.isCancelled else { return }
            }
            if step.needsMusic, skipsMusic { break }
            let isAgain = await perform(step)
            guard !Task.isCancelled else { return }
            if !isAgain { position += 1 }
        }
        guard !Task.isCancelled else { return }
        position = steps.count - 1
        tape.note("test", "done")
        end()
    }

    private func end() {
        watch?.stop()
        tape.setStep(nil)
        tape.end()
        (move, next) = (nil, nil)
        stage = .finished
    }

    private func askForMusic() async {
        (press, move, next) = (nil, nil, nil)
        stage = .music
        while press == nil || press == .again {
            try? await Task.sleep(for: .milliseconds(20))
            guard !Task.isCancelled else { return }
        }
        skipsMusic = press == .skip
        tape.note("person", skipsMusic ? "skipped the music" : "music is playing")
    }

    /// - Returns: Whether it is to be done again.
    private func perform(_ step: SqueezeTestStep) async -> Bool {
        (press, asked, heard, isWrong) = (nil, [], [], false)
        tape.setStep(step.id)
        tape.note("step", "begins")
        stage = .leadIn
        let start = clock.now + .seconds(SqueezeTestStep.leadIn * scale)
        move = nil
        for cue in step.cues {
            guard await wait(until: start + .seconds(cue.at * scale), then: cue.move) else { return leave(step) }
            stage = .moving
            move = cue.move
            if cue.move == .squeeze { asked.append(clock.now) }
            tape.note("prompt", cue.move.rawValue)
        }
        guard await wait(until: start + .seconds(step.length * scale), then: nil) else { return leave(step) }
        outcomes.append(outcome(of: step))
        tape.note("step", "ends")
        stage = .review
        move = nil
        guard await wait(until: clock.now + .seconds(SqueezeTestStep.review * scale), then: nil) else {
            // Looking back, there is nothing left to skip but the wait.
            guard press == .again, !Task.isCancelled else { return false }
            outcomes.removeLast()
            tape.note("person", "do it again")
            return true
        }
        return false
    }

    /// The step was left before its end.
    private func leave(_ step: SqueezeTestStep) -> Bool {
        guard !Task.isCancelled else { return false }
        let isAgain = press == .again
        tape.note("person", isAgain ? "do it again" : "skipped")
        if !isAgain {
            var outcome = outcome(of: step)
            outcome.isSkipped = true
            outcomes.append(outcome)
        }
        return isAgain
    }

    /// Counts down to that moment.
    /// - Returns: `false` if a button was pressed first.
    private func wait(until end: ContinuousClock.Instant, then move: SqueezeTestStep.Move?) async -> Bool {
        while clock.now < end {
            let left = Int(((end - clock.now) / .seconds(scale)).rounded(.up))
            if next?.seconds != left || next?.move != move { next = (move, left) }
            try? await clock.sleep(until: min(end, clock.now + .milliseconds(20)), tolerance: .milliseconds(1))
            guard !Task.isCancelled, press == nil else { return false }
        }
        return true
    }

    private func outcome(of step: SqueezeTestStep) -> Outcome {
        // People squeeze a little early, too.
        let early = Duration.seconds(0.3 * scale)
        let delays = asked.enumerated().compactMap { index, moment -> Double? in
            let end = index + 1 < asked.count ? asked[index + 1] - early : clock.now
            return heard.first { $0 >= moment - early && $0 < end }.map { max(($0 - moment) / .seconds(1), 0) }
        }
        return Outcome(
            id: step.id, title: step.title, asked: step.squeezes, heard: delays.count, slowest: delays.max(),
            wentWrong: isWrong)
    }
}
