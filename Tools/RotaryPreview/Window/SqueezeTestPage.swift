import BarKit
import SwiftUI

/// The squeeze test: when to squeeze and let go, and whether Rotary heard it.
struct SqueezeTestPage: View {
    let test: SqueezeTest
    /// The test of whether the Ting is found at all.
    let onOther: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    /// Hex types what it hears into whatever is in front. Here it does no harm.
    @State private var dictated = ""
    @FocusState private var isWritable: Bool

    var body: some View {
        VStack(spacing: 16) {
            if test.isRunning {
                GridSection(height: 190) { SqueezeCue(test: test) }
            }
            switch test.stage {
            case .notStarted: start
            case .music: music
            case .leadIn, .moving, .review: running
            case .finished: finished
            }
            if test.isRunning {
                TextField("What Hex writes lands here. It isn’t kept.", text: $dictated)
                    .textFieldStyle(.roundedBorder)
                    .focused($isWritable)
                    .onAppear { isWritable = true }
            }
        }
        .frame(width: 460)
        .padding(.top, 40)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: test.isRunning) { dictated = "" }
    }

    private var start: some View {
        MenuFlowView(
            step: MenuFlowStep(
                title: "Test squeezing the Ting",
                instruction: "\(test.steps.count) steps, about four and a half minutes. Do each move when the "
                    + "big word changes. Rotary, Hex and your shortcuts work as usual, so keep this window in "
                    + "front. The Ting’s sound is kept, and only on this\u{a0}Mac.",
                problem: test.problem),
            primary: MenuFlowAction("Start", action: test.start),
            cancel: MenuFlowAction("Back", action: onClose)
        ) {
            Button("Test whether the Ting is found instead", action: onOther)
                .buttonStyle(.link)
                .font(.callout)
        }
    }

    private var music: some View {
        MenuFlowView(
            step: MenuFlowStep(
                title: "Now play some music", step: test.position + 1, of: test.steps.count,
                instruction: "Start it in any app, then come back here. The last steps are the same with "
                    + "music on. If the music changes or breaks up, click That went\u{a0}wrong."),
            primary: MenuFlowAction("It’s playing", action: test.musicIsPlaying),
            cancel: MenuFlowAction("Finish now", action: test.finish)
        ) {
            Button("Skip the music steps", action: test.skip).buttonStyle(.link).font(.callout)
        }
    }

    private var running: some View {
        MenuFlowView(
            step: MenuFlowStep(
                title: test.step.title, step: test.position + 1, of: test.steps.count,
                instruction: test.step.instruction),
            primary: MenuFlowAction(test.isWrong ? "Marked as wrong" : "That went wrong", action: test.markWrong),
            cancel: MenuFlowAction("Finish now", action: test.finish)
        ) {
            HStack(spacing: 14) {
                Button("Do this step again", action: test.again)
                Button(test.stage == .review ? "Next" : "Skip it", action: test.skip)
            }
            .buttonStyle(.link)
            .font(.callout)
        }
    }

    private var finished: some View {
        MenuFlowView(
            step: MenuFlowStep(title: "Saved on this Mac", instruction: "Squeezes that Rotary heard, step by step."),
            primary: MenuFlowAction("Done", action: onClose),
            cancel: MenuFlowAction("Show the files") {
                if let folder = test.folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            }
        ) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 5) {
                ForEach(test.outcomes) { outcome in
                    GridRow {
                        Text(outcome.title)
                        Text(outcome.isSkipped ? "Skipped" : "\(outcome.heard) of \(outcome.asked)").monospacedDigit()
                        Text(outcome.wentWrong ? "Marked as wrong" : "").foregroundStyle(.secondary)
                    }
                }
            }
            .font(.callout)
        }
    }
}

/// The big word, and how long until the next one.
private struct SqueezeCue: View {
    let test: SqueezeTest

    var body: some View {
        VStack(spacing: 8) {
            Text(word)
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .foregroundStyle(test.move == .squeeze || test.move == .talk ? Color.accentColor : .primary)
            if let next = test.next, test.stage != .music {
                Text(countdown(next)).font(.title2).monospacedDigit().foregroundStyle(.secondary)
            }
            Label(
                test.isHeard ? "Rotary hears a squeeze" : "Rotary hears nothing held",
                systemImage: test.isHeard ? "circle.fill" : "circle"
            )
            .font(.callout)
            .foregroundStyle(test.isHeard ? Color.accentColor : .secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var word: String {
        switch test.stage {
        case .music: "Music"
        case .leadIn: "Get ready"
        case .review: test.outcomes.last.map { "Heard \($0.heard) of \($0.asked)" } ?? ""
        default: test.move?.word ?? ""
        }
    }

    private func countdown(_ next: (move: SqueezeTestStep.Move?, seconds: Int)) -> String {
        if let move = next.move { return "\(move.word) in \(next.seconds)" }
        return test.stage == .review ? "Next step in \(next.seconds)" : "Done in \(next.seconds)"
    }
}
