/// One kind of squeezing in the squeeze test, move by move.
struct SqueezeTestStep: Identifiable, Equatable, Sendable {
    enum Move: String, Sendable {
        case squeeze, letGo, talk, quiet

        var word: String {
            switch self {
            case .squeeze: "Squeeze"
            case .letGo: "Let go"
            case .talk: "Talk"
            case .quiet: "Stay quiet"
            }
        }
    }

    struct Cue: Equatable, Sendable {
        /// Seconds after the first move.
        var at: Double
        var move: Move
    }

    let id: String
    let title: String
    let instruction: String
    let cues: [Cue]
    /// Seconds from the first move to the end.
    let length: Double
    var needsMusic = false

    var squeezes: Int { cues.count { $0.move == .squeeze } }

    /// Seconds to read what comes next, and to look back at what was heard.
    static let leadIn = 4.0
    static let review = 3.0

    /// - Parameter squeezes: How long each is held, and the pause after it.
    init(
        id: String, title: String, instruction: String, squeezes: [(held: Double, pause: Double)],
        during: [Cue] = [], needsMusic: Bool = false
    ) {
        var (cues, time) = ([Cue](), 0.0)
        for squeeze in squeezes {
            cues += [Cue(at: time, move: .squeeze), Cue(at: time + squeeze.held, move: .letGo)]
            time += squeeze.held + squeeze.pause
        }
        self.id = id
        self.title = title
        self.instruction = instruction
        self.cues = (cues + during).sorted { $0.at < $1.at }
        self.length = time
        self.needsMusic = needsMusic
    }
}

extension SqueezeTestStep {
    static let all = [
        SqueezeTestStep(
            id: "first", title: "The first squeeze", instruction: "Say hello while you hold it.",
            squeezes: [(2, 6)]),
        SqueezeTestStep(
            id: "normal", title: "Three normal squeezes", instruction: "Say hello in each one.",
            squeezes: [(2, 4), (2, 4), (2, 4)]),
        SqueezeTestStep(
            id: "quick", title: "Five quick squeezes", instruction: "One second on, one second off. No need to talk.",
            squeezes: [(1, 1), (1, 1), (1, 1), (1, 1), (1, 3)]),
        SqueezeTestStep(
            id: "talk", title: "Hold it and talk", instruction: "Count out loud the whole time.",
            squeezes: [(7, 3)]),
        SqueezeTestStep(
            id: "silence", title: "Hold it in silence", instruction: "Don’t say anything.",
            squeezes: [(7, 3)]),
        SqueezeTestStep(
            id: "long", title: "One long hold", instruction: "Keep holding. Talk and go quiet when it says so.",
            squeezes: [(18, 3)],
            during: [Cue(at: 2, move: .talk), Cue(at: 6, move: .quiet), Cue(at: 12, move: .talk)]),
        SqueezeTestStep(
            id: "soft", title: "Three soft let-gos", instruction: "Say hello, then let go as gently as you can.",
            squeezes: [(2, 3), (2, 3), (2, 3)]),
        SqueezeTestStep(
            id: "pauses", title: "Longer and longer pauses", instruction: "Six short squeezes. Say hello in each one.",
            squeezes: [(1.5, 1), (1.5, 2), (1.5, 3), (1.5, 5), (1.5, 8), (1.5, 3)]),
        SqueezeTestStep(
            id: "music-normal", title: "Music: two normal squeezes", instruction: "Say hello in each one.",
            squeezes: [(2, 4), (2, 4)], needsMusic: true),
        SqueezeTestStep(
            id: "music-quick", title: "Music: four quick squeezes", instruction: "One second on, one second off.",
            squeezes: [(1, 1), (1, 1), (1, 1), (1, 3)], needsMusic: true),
        SqueezeTestStep(
            id: "music-hold", title: "Music: hold it", instruction: "Count out loud, then go quiet when it says so.",
            squeezes: [(8, 3)], during: [Cue(at: 4, move: .quiet)], needsMusic: true),
        SqueezeTestStep(
            id: "music-soft", title: "Music: three soft let-gos", instruction: "Say hello, then let go gently.",
            squeezes: [(2, 2), (2, 4), (2, 3)], needsMusic: true),
    ]
}
