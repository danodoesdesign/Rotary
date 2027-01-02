import SwiftUI

/// One step of a flow in a glass panel: title and step label, an optional
/// note, the instruction, the app's control, an optional quiet problem, and
/// the Cancel and primary buttons. Shown in `MenuPanel`'s `takeover:` slot so
/// the flow has the whole menu for a moment.
///
/// The app owns the state machine and passes the current `MenuFlowStep`; the
/// view animates between steps with `MenuTheme.Motion.quick`. The primary
/// action is the default action (Return) and is disabled while `isBusy`, so a
/// save cannot be sent twice while one write is in flight.
public struct MenuFlowView<Content: View>: View {
    private let step: MenuFlowStep
    private let primary: MenuFlowAction
    private let cancel: MenuFlowAction?
    private let isBusy: Bool
    private let content: Content

    public init(
        step: MenuFlowStep,
        primary: MenuFlowAction,
        cancel: MenuFlowAction? = nil,
        isBusy: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.step = step
        self.primary = primary
        self.cancel = cancel
        self.isBusy = isBusy
        self.content = content()
    }

    public var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.flowSpacing) {
                header
                if let note = step.note {
                    MenuNote(note)
                }
                Text(step.instruction)
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .fixedSize(horizontal: false, vertical: true)
                content
                    .foregroundStyle(Color(nsColor: .labelColor))
                if let problem = step.problem {
                    MenuNote(problem)
                }
                buttons
            }
        }
        .animation(MenuTheme.Motion.quick, value: step)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(step.accessibilityLabel)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(step.title)
                .font(MenuTheme.Typography.title)
                .foregroundStyle(Color(nsColor: .labelColor))
            Spacer()
            if let stepLabel = step.stepLabel {
                Text(stepLabel)
                    .font(MenuTheme.Typography.description)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
        }
    }

    private var buttons: some View {
        HStack {
            if let cancel {
                Button(action: { cancel.action() }) { Text(verbatim: cancel.title) }
            }
            Spacer()
            Button(action: { primary.action() }) { Text(verbatim: primary.title) }
                .keyboardShortcut(.defaultAction)
                .disabled(isBusy)
        }
        .controlSize(.small)
    }
}

/// The slider the previews put in the content slot.
private struct PreviewSlider: View {
    @Binding var value: Double

    var body: some View {
        HStack(spacing: MenuTheme.Track.spacing) {
            TrackIcon(systemImage: "apple.logo")
                .accessibilityHidden(true)
            Slider(value: $value, in: 0...100)
                .controlSize(.large)
                .frame(height: MenuTheme.Track.rowHeight)
                .accessibilityLabel(Text(verbatim: "Brightness"))
                .accessibilityValue(Text(verbatim: "\(Int(value.rounded()))%"))
        }
    }
}

#Preview("Step 1 of 2") {
    @Previewable @State var value = 50.0
    MenuFlowView(
        step: MenuFlowStep(
            title: "Match the maximum",
            step: 1,
            of: 2,
            instruction: "The display is at its brightest. Adjust the slider until the two match, then save."
        ),
        primary: MenuFlowAction("Save") {},
        cancel: MenuFlowAction("Cancel") {}
    ) {
        PreviewSlider(value: $value)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Step 2 of 2, with note and problem") {
    @Previewable @State var value = 80.0
    MenuFlowView(
        step: MenuFlowStep(
            title: "Match the minimum",
            step: 2,
            of: 2,
            note: "Maximum brightness saved.",
            instruction: "The display is at its dimmest. Adjust the slider again until the two match, then save.",
            problem: "The slider needs to be lower than it was for the maximum."
        ),
        primary: MenuFlowAction("Save") {},
        cancel: MenuFlowAction("Cancel") {}
    ) {
        PreviewSlider(value: $value)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Busy") {
    @Previewable @State var value = 20.0
    MenuFlowView(
        step: MenuFlowStep(
            title: "Match the minimum",
            step: 2,
            of: 2,
            note: "Maximum brightness saved.",
            instruction: "The display is at its dimmest. Adjust the slider again until the two match, then save."
        ),
        primary: MenuFlowAction("Save") {},
        cancel: MenuFlowAction("Cancel") {},
        isBusy: true
    ) {
        PreviewSlider(value: $value)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Single step") {
    @Previewable @State var value = 50.0
    MenuFlowView(
        step: MenuFlowStep(
            title: "Set the level",
            instruction: "Adjust the slider to the level you want, then apply."
        ),
        primary: MenuFlowAction("Apply") {}
    ) {
        PreviewSlider(value: $value)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("In a panel takeover") {
    @Previewable @State var value = 50.0
    MenuPanel {
        Text(verbatim: "Header")
            .font(MenuTheme.Typography.title)
    } hero: {
        Text(verbatim: "Hidden hero")
    } sections: {
        Text(verbatim: "Hidden section")
    } footer: {
        Text(verbatim: "Hidden footer")
    } takeover: {
        MenuFlowView(
            step: MenuFlowStep(
                title: "Match the maximum",
                step: 1,
                of: 2,
                instruction: "The display is at its brightest. Adjust the slider until the two match, then save."
            ),
            primary: MenuFlowAction("Save") {},
            cancel: MenuFlowAction("Cancel") {}
        ) {
            PreviewSlider(value: $value)
        }
    }
    .padding()
}
