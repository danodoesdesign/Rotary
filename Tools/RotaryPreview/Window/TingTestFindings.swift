import AppKit
import BarKit
import SwiftUI

/// What the guided test found, and where to find the details.
struct TingTestFindings: View {
    let test: TingTest
    let onClose: @MainActor () -> Void

    var body: some View {
        MenuFlowView(
            step: MenuFlowStep(
                title: test.result?.adapter == nil ? "No adapter found" : "That’s everything",
                instruction: test.result?.isPretend == true
                    ? "This was made-up sound, not a real Ting." : "Here’s what Rotary could tell.",
                problem: test.problem),
            primary: MenuFlowAction("Try it in the menu", action: onClose),
            cancel: MenuFlowAction("Test again", action: test.start)
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(test.result?.findings ?? []) { finding in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: symbol(finding.kind))
                            .foregroundStyle(colour(finding.kind))
                            .accessibilityLabel(label(finding.kind))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(finding.title)
                                .bold()
                            Text(finding.detail)
                                .font(.callout)
                                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }

                if let folder = test.folder {
                    HStack(spacing: 14) {
                        Button("Show the results in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([folder.appending(path: "report.md")])
                        }
                        if test.hasSound {
                            Button("Delete the sound", action: test.deleteSound)
                        }
                    }
                    .buttonStyle(.link)
                    .foregroundStyle(Color(nsColor: .linkColor))
                    .font(.callout)
                }
            }
        }
    }

    private func symbol(_ kind: TingTestFinding.Kind) -> String {
        switch kind {
        case .good: "checkmark.circle.fill"
        case .bad: "exclamationmark.triangle.fill"
        case .note: "info.circle.fill"
        }
    }

    private func colour(_ kind: TingTestFinding.Kind) -> Color {
        switch kind {
        case .good: Color(nsColor: .systemGreen)
        case .bad: Color(nsColor: .systemOrange)
        case .note: Color(nsColor: .secondaryLabelColor)
        }
    }

    private func label(_ kind: TingTestFinding.Kind) -> String {
        switch kind {
        case .good: "Works"
        case .bad: "Problem"
        case .note: "Note"
        }
    }
}
