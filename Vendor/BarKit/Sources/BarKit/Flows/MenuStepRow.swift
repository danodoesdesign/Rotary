import SwiftUI

/// One line of a checklist: a step that is done, the one to do next, or one
/// still to come. A page of these shows where someone is; `MenuFlowView` is for
/// steps taken one page at a time.
public struct MenuStepRow: View {
    public enum Progress: String, CaseIterable, Sendable {
        case done
        case current
        case later

        /// What VoiceOver says for it, since the symbol and colour are silent.
        public var accessibilityValue: String {
            switch self {
            case .done: "Done"
            case .current: "Next"
            case .later: "Later"
            }
        }
    }

    private let title: String
    private let progress: Progress
    private let accessibilityDetail: String?

    /// - Parameter accessibilityDetail: Words VoiceOver reads after the title,
    ///   for something the page shows away from the row.
    public init(_ title: String, progress: Progress, accessibilityDetail: String? = nil) {
        self.title = title
        self.progress = progress
        self.accessibilityDetail = accessibilityDetail
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: MenuTheme.Metrics.sectionSpacing) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title)
                .fontWeight(progress == .current ? .semibold : .regular)
                .foregroundStyle(Color(nsColor: progress == .later ? .secondaryLabelColor : .labelColor))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, accessibilityDetail].compactMap(\.self).joined(separator: ", "))
        .accessibilityValue(progress.accessibilityValue)
    }

    private var symbol: String {
        switch progress {
        case .done: "checkmark.circle.fill"
        case .current: "exclamationmark.circle.fill"
        case .later: "circle"
        }
    }

    private var tint: Color {
        switch progress {
        case .done: Color(nsColor: .systemGreen)
        case .current: Color(nsColor: .systemOrange)
        case .later: Color(nsColor: .tertiaryLabelColor)
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
        MenuStepRow("Plugged in", progress: .done)
        MenuStepRow("Switched on", progress: .current, accessibilityDetail: "Press the button on the back")
        MenuStepRow("Calibrated", progress: .later)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
