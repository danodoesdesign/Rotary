import SwiftUI

/// Presence and selection have one source of truth. A host can reserve the
/// primary position even while the selected wired device is unplugged.
public enum DeviceShelfState: Equatable, Sendable {
    case empty, primary, both, secondary

    public init(primary: Bool, secondary: Bool) {
        switch (primary, secondary) {
        case (false, false): self = .empty
        case (true, false): self = .primary
        case (true, true): self = .both
        case (false, true): self = .secondary
        }
    }

    public var showsPrimary: Bool { self == .primary || self == .both }
    public var showsSecondary: Bool { self == .secondary || self == .both }

    /// A preference survives a disconnect without exposing the absent editor.
    public func editsSecondary(preferred: Bool) -> Bool {
        self == .secondary || (self == .both && preferred)
    }
}

/// Supply each column as a heading followed by a grid of the same height.
/// The original stage keeps its identity, including its Metal view, as it
/// narrows. The arriving stage travels in from the outer edge at its own size.
public struct DeviceShelf<Primary: View, Secondary: View>: View {
    private let state: DeviceShelfState
    private let primary: () -> Primary
    private let secondary: () -> Secondary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        _ state: DeviceShelfState,
        @ViewBuilder primary: @escaping () -> Primary,
        @ViewBuilder secondary: @escaping () -> Secondary
    ) {
        self.state = state
        self.primary = primary
        self.secondary = secondary
    }

    // The layout drives insertion and resizing with the same progress.
    // On removal SwiftUI snapshots the old column, so it needs its own exit.
    private func exit(to edge: Edge) -> AnyTransition {
        reduceMotion ? .identity : .asymmetric(insertion: .identity, removal: .move(edge: edge))
    }

    public var body: some View {
        ShelfLayout(state) {
            if state.showsPrimary {
                VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing, content: primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(exit(to: .leading))
            }
            if state.showsSecondary {
                VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing, content: secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutValue(key: SecondaryColumn.self, value: true)
                    .transition(exit(to: .trailing))
            }
        }
        .clipped()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.30), value: state)
    }
}

private enum SecondaryColumn: LayoutValueKey {
    static let defaultValue = false
}

/// Anchor the outside edges. During a push the existing well changes width
/// and the new well slides in at half width, keeping the gap between them.
struct ShelfLayout: Layout {
    var animatableData: AnimatablePair<CGFloat, CGFloat>

    init(_ state: DeviceShelfState) {
        animatableData = AnimatablePair(state.showsPrimary ? 1 : 0, state.showsSecondary ? 1 : 0)
    }

    func column(secondary: Bool, in width: CGFloat) -> CGRect {
        let half = max(0, (width - MenuTheme.Metrics.sectionSpacing) / 2)
        let (left, right) = (animatableData.first, animatableData.second)
        let size = width - (width - half) * (secondary ? left : right)
        let origin = secondary ? width - size * right : size * (left - 1)
        return CGRect(x: origin, y: 0, width: size, height: 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? MenuTheme.Metrics.width - 2 * MenuTheme.Metrics.contentInset
        let height = subviews.map { view in
            let frame = column(secondary: view[SecondaryColumn.self], in: width)
            return view.sizeThatFits(.init(width: frame.width, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let frame = column(secondary: view[SecondaryColumn.self], in: bounds.width)
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.maxY), anchor: .bottomLeading,
                proposal: .init(width: frame.width, height: nil))
        }
    }
}
