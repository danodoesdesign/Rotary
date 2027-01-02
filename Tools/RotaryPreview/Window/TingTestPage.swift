import BarKit
import BarKitDevices
import RotaryDevices
import SwiftUI

/// The guided test, one step at a time, on BarKit's flow panel.
struct TingTestPage: View {
    @Bindable var test: TingTest
    let onClose: @MainActor () -> Void

    var body: some View {
        VStack(spacing: 16) {
            GridSection(height: 190) {
                if test.isRunning, test.adapter != nil {
                    LevelTrace(levels: test.trace)
                } else {
                    DeviceStage(.ting, isConnected: test.stage == .finished && test.result?.adapter != nil)
                }
            }

            switch test.stage {
            case .notStarted: start
            case .notAllowed: microphone
            case .asking, .resting, .listening: TingTestStepView(test: test, onClose: onClose)
            case .finished: TingTestFindings(test: test, onClose: onClose)
            }
        }
        .frame(width: 460)
        // Pinned to the top, so nothing jumps from one step to the next.
        .padding(.top, 64)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var start: some View {
        MenuFlowView(
            step: MenuFlowStep(
                title: "Test your Ting with Rotary",
                instruction: "This takes about five minutes. It shows whether Rotary can tell when "
                    + "your\u{a0}Ting is plugged in. Have the Ting and its adapter ready, and choose Allow "
                    + "if\u{a0}your\u{a0}Mac asks about the microphone."),
            primary: MenuFlowAction("Start", action: test.start),
            cancel: MenuFlowAction("Back", action: onClose)
        ) {
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Keep the sound of each step", isOn: $test.keepsSound)
                Text("It stays on this Mac, and you can delete it at the end.")
                    .font(.callout)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
        }
    }

    private var microphone: some View {
        MenuFlowView(
            step: MenuFlowStep(
                title: "Allow the microphone",
                instruction: "Turn on \(PreviewIdentity.name) in System Settings, under Privacy & Security, "
                    + "Microphone. Then come back and start again."),
            primary: MenuFlowAction("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(url)
                }
            },
            cancel: MenuFlowAction("Back", action: test.stop)
        ) {}
    }
}
