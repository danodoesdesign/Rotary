import SwiftUI

/// An error that lies over the menu until someone closes it: what went wrong,
/// what to do about it, and the original words behind a Details link.
///
/// Put it in an overlay rather than in a section, so an error that arrives
/// never pushes a button away from the pointer:
///
/// ```swift
/// MenuPanel { … }
///     .overlay(alignment: .bottom) {
///         if let error {
///             MenuErrorCard(title: error.title, message: error.message, details: error.details) { dismiss() }
///                 .id(error)
///                 .padding(MenuTheme.Metrics.verticalInset)
///                 .transition(.opacity)
///         }
///     }
/// ```
///
/// An overlay doesn't make the menu taller. A menu of only a row or two needs a
/// `.frame(minHeight:)` while the card shows, or its open details are cut off.
public struct MenuErrorCard: View {
    private let title: String
    private let message: String
    private let details: String?
    private let dismiss: () -> Void

    @State private var showsDetails: Bool

    /// - Parameters:
    ///   - details: The original error. Leave it out when it says no more than
    ///     `message`, and the card has no Details link.
    ///   - initiallyShowsDetails: Whether the details start open.
    public init(
        title: String,
        message: String,
        details: String? = nil,
        initiallyShowsDetails: Bool = false,
        dismiss: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.details = details
        self.dismiss = dismiss
        _showsDetails = State(initialValue: initiallyShowsDetails)
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: MenuTheme.Metrics.trayCornerRadius)
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
            Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(MenuTheme.Typography.title)
                .symbolRenderingMode(.multicolor)
            Text(message)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if showsDetails, let details { MenuErrorDetails(details) }
            HStack {
                if details != nil {
                    Button(showsDetails ? "Hide details" : "Details") { showsDetails.toggle() }
                        .buttonStyle(.link)
                }
                Spacer()
                Button("OK", action: dismiss)
                    .keyboardShortcut(.cancelAction)
            }
            .controlSize(.small)
        }
        .padding(MenuTheme.Metrics.contentInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor), in: shape)
        .overlay {
            shape.strokeBorder(MenuTheme.Palette.hairline, lineWidth: MenuTheme.Metrics.cardBorderWidth)
        }
        .shadow(
            color: MenuTheme.Palette.trayShadow, radius: MenuTheme.Metrics.trayShadowRadius,
            y: MenuTheme.Metrics.trayShadowOffset
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Error: \(title)")
    }
}

#Preview("With details") {
    MenuErrorCard(
        title: "Couldn’t save the level",
        message: "The device didn’t answer. Check its cable and try again.",
        details: "Request failed with HTTP 500",
        dismiss: {}
    )
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Details open") {
    MenuErrorCard(
        title: "Couldn’t save the level",
        message: "The device didn’t answer. Check its cable and try again.",
        details: "Request failed with HTTP 500",
        initiallyShowsDetails: true,
        dismiss: {}
    )
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}

#Preview("Message only") {
    MenuErrorCard(title: "Couldn’t save the level", message: "Try again in a moment.", dismiss: {})
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}
