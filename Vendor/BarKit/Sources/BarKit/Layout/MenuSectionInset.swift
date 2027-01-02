import SwiftUI

/// Which of the two horizontal insets a section of a `MenuPanel` sits at.
///
/// Sections default to `.row`, the inset for hover-highlighted rows: the row's
/// own horizontal padding brings its text back to the content inset, so hover
/// washes reach almost to the panel edge while text lines up with the header.
/// A section without hover rows (a slider, a meter, a note) asks for `.content`
/// so its edges land on the same line without any padding of its own.
public enum MenuSectionInset: Sendable, Hashable, CaseIterable {
    /// `MenuTheme.Metrics.rowInset`, for sections made of `.menuRow` buttons
    /// and other hover-highlighted rows.
    case row
    /// `MenuTheme.Metrics.contentInset`, for sections whose content should
    /// line up with the header directly.
    case content

    /// The horizontal padding this inset resolves to.
    public var horizontalInset: CGFloat {
        switch self {
        case .row:
            MenuTheme.Metrics.rowInset
        case .content:
            MenuTheme.Metrics.contentInset
        }
    }
}

extension ContainerValues {
    /// The inset a `MenuPanel` gives a top-level section or footer child.
    /// Set it with `View.menuSectionInset(_:)`.
    @Entry public var menuSectionInset: MenuSectionInset = .row
}

extension View {
    /// Overrides the horizontal inset `MenuPanel` gives this section. Apply it
    /// to a top-level child of the panel's `sections` or `footer` builder.
    public func menuSectionInset(_ inset: MenuSectionInset) -> some View {
        containerValue(\.menuSectionInset, inset)
    }
}

#Preview {
    MenuPanel {
        Text(verbatim: "Header")
    } sections: {
        Button(action: {}) { Text(verbatim: "A row-inset section") }
            .buttonStyle(.menuRow)
        Text(verbatim: "A content-inset section")
            .menuSectionInset(.content)
    }
    .padding()
}
