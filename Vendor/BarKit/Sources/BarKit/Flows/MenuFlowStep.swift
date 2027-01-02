import SwiftUI

/// One step of a flow: the words a `MenuFlowView` shows around the app's
/// control. The app keeps its own state machine and maps each state to one of
/// these; the kit only presents it.
public struct MenuFlowStep: Hashable, Sendable {
    /// The step's title, in the header row.
    public var title: String
    /// 1-based position of this step; nil for a single-step flow.
    public var index: Int?
    /// Total number of steps; nil for a single-step flow.
    public var count: Int?
    /// A quiet footnote above the instruction, such as what the previous
    /// step saved.
    public var note: String?
    /// Body text telling the user what to do.
    public var instruction: String
    /// A quiet refusal shown under the content. Never red: a refused save is a
    /// state the user can fix, not an error.
    public var problem: String?

    public init(
        title: String,
        step index: Int? = nil,
        of count: Int? = nil,
        note: String? = nil,
        instruction: String,
        problem: String? = nil
    ) {
        self.title = title
        self.index = index
        self.count = count
        self.note = note
        self.instruction = instruction
        self.problem = problem
    }

    /// "1 of 2" when both `index` and `count` are set, otherwise nil.
    public var stepLabel: String? {
        guard let index, let count else { return nil }
        return "\(index) of \(count)"
    }

    /// "<title>, step 1 of 2" for a numbered step, or just the title.
    public var accessibilityLabel: String {
        guard let stepLabel else { return title }
        return "\(title), step \(stepLabel)"
    }
}

/// A button in a flow's action row: its title and what pressing it does.
public struct MenuFlowAction: Sendable {
    public var title: String
    public var action: @MainActor () -> Void

    public init(_ title: String, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.action = action
    }
}

#Preview {
    let step = MenuFlowStep(
        title: "Match the maximum",
        step: 1,
        of: 2,
        instruction: "Adjust the slider until the two match, then save."
    )
    VStack(alignment: .leading, spacing: MenuTheme.Metrics.labelSpacing) {
        Text(step.title)
            .font(MenuTheme.Typography.title)
        Text(step.stepLabel ?? "No step label")
            .font(MenuTheme.Typography.description)
            .foregroundStyle(.secondary)
        Text(step.accessibilityLabel)
            .font(MenuTheme.Typography.description)
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
