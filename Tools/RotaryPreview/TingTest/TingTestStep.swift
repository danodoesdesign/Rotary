/// One thing to do in the guided test, and what to listen to once it is done.
struct TingTestStep: Identifiable, Equatable, Sendable {
    enum Start: Equatable, Sendable {
        /// When the person says so.
        case button(String)
        /// When the Mac sees a new sound device, or sees it go.
        case adapterArrives, adapterLeaves
        /// At once.
        case now
    }

    enum Listening: Equatable, Sendable {
        case nothing
        /// For this many seconds of sound.
        case quiet(seconds: Double)
        /// Until this many squeezes have been heard, or the person moves on.
        case squeezes(Int)
    }

    /// What its silence is an example of.
    enum Side: String, Codable, Sendable {
        case empty, pluggedIn
    }

    let id: String
    let title: String
    let instruction: String
    var start: Start
    var listening: Listening
    var side: Side?
    /// Seconds to leave the Ting alone for before listening.
    var rest: Double = 0
}

extension TingTestStep {
    static let all: [TingTestStep] =
        [
            TingTestStep(
                id: "adapter-out", title: "Unplug everything",
                instruction: "Take the Ting out of its adapter, and the adapter out of your Mac.",
                start: .button("It’s out"), listening: .nothing),
            TingTestStep(
                id: "empty-1", title: "Plug the adapter in, empty",
                instruction: "Put it in your Mac with nothing in it. The test carries on by itself.",
                start: .adapterArrives, listening: .quiet(seconds: 20), side: .empty),
            TingTestStep(
                id: "ting-1", title: "Plug the Ting into the adapter",
                instruction: "Use the microphone socket, then leave the Ting alone for 20 seconds.",
                start: .button("It’s in"), listening: .quiet(seconds: 20), side: .pluggedIn),
            TingTestStep(
                id: "released", title: "Squeeze once and let go",
                instruction: "Then put the Ting down and wait 20 seconds.",
                start: .button("Done"), listening: .quiet(seconds: 20), side: .pluggedIn),
            TingTestStep(
                id: "held", title: "Squeeze and hold",
                instruction: "Don’t talk. Keep holding for 10 seconds.",
                start: .button("I’m holding it"), listening: .quiet(seconds: 10)),
            TingTestStep(
                id: "hello", title: "Say hello three times",
                instruction: "Let go first. Then squeeze, say hello and let go. Leave a second or two "
                    + "between each one.",
                start: .now, listening: .squeezes(3)),
        ]
        + (2...4).map { effect in
            TingTestStep(
                id: "effect-\(effect)", title: "Try the next effect",
                instruction: "Press the orange button once. Then squeeze, say hello and let go.",
                start: .now, listening: .squeezes(1))
        }
        + (2...4).flatMap { round in
            [
                TingTestStep(
                    id: "empty-\(round)", title: "Pull the Ting out",
                    instruction: "Leave the adapter in your Mac, then wait 10 seconds.",
                    start: .button("It’s out"), listening: .quiet(seconds: 10), side: .empty),
                TingTestStep(
                    id: "ting-\(round)", title: "Plug the Ting back in",
                    instruction: "Leave the handle alone, then wait 10 seconds.",
                    start: .button("It’s in"), listening: .quiet(seconds: 10), side: .pluggedIn),
            ]
        }
        + [
            TingTestStep(
                id: "asleep", title: "Let the Ting fall asleep",
                instruction: "Leave it alone for six minutes. Skip this if you’re short of time.",
                start: .button("Start waiting"), listening: .quiet(seconds: 20), rest: 360),
            TingTestStep(
                id: "adapter-gone", title: "Take the adapter out",
                instruction: "Unplug it from your Mac. That’s the last step.",
                start: .adapterLeaves, listening: .nothing),
        ]
}
