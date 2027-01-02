import BarKit
import SwiftUI

/// One step of the guided test: what to do, then how it is going.
struct TingTestStepView: View {
    let test: TingTest
    let onClose: @MainActor () -> Void

    var body: some View {
        MenuFlowView(
            step: MenuFlowStep(
                title: test.step.title, step: test.position + 1, of: test.steps.count,
                instruction: test.step.instruction, problem: test.problem),
            primary: MenuFlowAction(button, action: test.done),
            cancel: MenuFlowAction("Stop", action: onClose),
            isBusy: isBusy
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if test.stage != .asking {
                    ProgressView(value: test.progress) {
                        Text(progress)
                            .font(.callout)
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    }
                }
                if test.position > 0 {
                    HStack(spacing: 14) {
                        Button("Start this step again", action: test.again)
                        Button("Skip it", action: test.skip)
                    }
                    .buttonStyle(.link)
                    .foregroundStyle(Color(nsColor: .linkColor))
                    .font(.callout)
                }
            }
        }
    }

    /// There is nothing to press while it listens to silence.
    private var isBusy: Bool {
        if case .squeezes = test.step.listening { return false }
        return test.stage != .asking || test.step.start == .adapterLeaves
    }

    private var button: String {
        switch test.step.start {
        case .button(let title): test.stage == .asking ? title : "Listening"
        case .adapterArrives: test.stage == .asking ? "It’s in, but nothing happened" : "Listening"
        case .adapterLeaves: "Waiting"
        case .now: "I’ve done it"
        }
    }

    private var progress: String {
        switch test.step.listening {
        case .squeezes(let count): "Heard \(test.squeezes) of \(count)"
        case .quiet where test.stage == .resting:
            "\(left(of: test.step.rest)) left. You can use your Mac for other things."
        case .quiet(let seconds): "\(left(of: seconds)) left"
        case .nothing: ""
        }
    }

    private func left(of seconds: Double) -> String {
        Duration.seconds((seconds * (1 - test.progress)).rounded(.up))
            .formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}
