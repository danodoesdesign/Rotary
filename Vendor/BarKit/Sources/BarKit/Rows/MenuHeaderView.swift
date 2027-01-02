import SwiftUI

/// The device name and its state at the top of the menu, laid out like the
/// device rows in the system menus: the title in bold, a quiet selectable
/// status line beneath it, and a small spinner with activity text on the
/// trailing edge while the app is busy. The text carries the state; there is
/// no status dot and no icon.
///
/// With an `alternateTitle`, the title becomes a plain button: clicking it
/// shows the other name until the pointer leaves. An `accessory`, such as a
/// `HelpButton`, sits beside the title.
public struct MenuHeaderView<Accessory: View>: View {
    let title: String
    var alternateTitle: String?
    var alternateTitleHelp: String
    let status: String
    var isError: Bool
    var isBusy: Bool
    var busyText: String?
    var busyAccessibilityLabel: String
    @ViewBuilder let accessory: Accessory

    @State private var showsAlternateTitle = false

    public init(
        title: String,
        alternateTitle: String? = nil,
        alternateTitleHelp: String = "Click to show the other name",
        status: String,
        isError: Bool = false,
        isBusy: Bool = false,
        busyText: String? = nil,
        busyAccessibilityLabel: String = "Updating",
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.alternateTitle = alternateTitle
        self.alternateTitleHelp = alternateTitleHelp
        self.status = status
        self.isError = isError
        self.isBusy = isBusy
        self.busyText = busyText
        self.busyAccessibilityLabel = busyAccessibilityLabel
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(alignment: .top, spacing: MenuTheme.Metrics.headerSpacing) {
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.headerLabelSpacing) {
                HStack(spacing: MenuTheme.Metrics.headerAccessorySpacing) {
                    if let alternateTitle {
                        Button(action: toggleTitle) {
                            Text(showsAlternateTitle ? alternateTitle : title)
                                .font(MenuTheme.Typography.title)
                        }
                        .buttonStyle(.plain)
                        .help(alternateTitleHelp)
                        .accessibilityLabel(showsAlternateTitle ? alternateTitle : title)
                        .accessibilityHint(Text(verbatim: "Shows the other name"))
                        .onHover { isHovering in
                            if !isHovering {
                                showsAlternateTitle = false
                            }
                        }
                    } else {
                        Text(title)
                            .font(MenuTheme.Typography.title)
                    }
                    accessory
                }

                Text(status)
                    .font(MenuTheme.Typography.status)
                    .foregroundStyle(isError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onDisappear { showsAlternateTitle = false }
            .onChange(of: title) { showsAlternateTitle = false }
            .onChange(of: alternateTitle) { showsAlternateTitle = false }

            // The least the title block and the busy indicator ever come to
            // each other, as the reference menus drew it.
            Spacer(minLength: MenuTheme.Metrics.rowControlSpacing)

            if isBusy {
                VStack(alignment: .trailing, spacing: MenuTheme.Metrics.headerLabelSpacing) {
                    ProgressView()
                        .controlSize(.small)
                        .frame(height: MenuTheme.Metrics.busyIndicatorHeight)
                        .accessibilityLabel(busyAccessibilityLabel)
                    if let busyText {
                        Text(busyText)
                            .font(MenuTheme.Typography.status)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                .layoutPriority(1)
                .transition(.opacity)
            }
        }
        // Title plus one status line, so the busy indicator never changes the
        // header height and nothing below it shifts.
        .frame(minHeight: MenuTheme.Metrics.headerMinHeight, alignment: .top)
        .animation(MenuTheme.Motion.quick, value: isBusy)
    }

    private func toggleTitle() {
        showsAlternateTitle.toggle()
    }
}

extension MenuHeaderView where Accessory == EmptyView {
    /// A header with nothing beside the title.
    public init(
        title: String,
        alternateTitle: String? = nil,
        alternateTitleHelp: String = "Click to show the other name",
        status: String,
        isError: Bool = false,
        isBusy: Bool = false,
        busyText: String? = nil,
        busyAccessibilityLabel: String = "Updating"
    ) {
        self.init(
            title: title,
            alternateTitle: alternateTitle,
            alternateTitleHelp: alternateTitleHelp,
            status: status,
            isError: isError,
            isBusy: isBusy,
            busyText: busyText,
            busyAccessibilityLabel: busyAccessibilityLabel
        ) {
            EmptyView()
        }
    }
}

#Preview("Plain") {
    MenuHeaderView(title: "Example Device", status: "Connected")
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Alternate name") {
    MenuHeaderView(title: "Example Device", alternateTitle: "EXD-1700 Rev B", status: "Connected")
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Busy") {
    MenuHeaderView(title: "Example Device", status: "Connected", isBusy: true, busyText: "Arranging…")
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Error") {
    MenuHeaderView(title: "Example Device", status: "Not responding. Check the cable.", isError: true)
        .frame(width: MenuTheme.Metrics.width)
        .padding()
}

#Preview("Accessory") {
    MenuHeaderView(title: "Example Device", status: "Connected") {
        HelpButton(
            help: "This model has not been verified. Click for details.",
            accessibilityLabel: "About detection"
        ) { dismiss in
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.flowSpacing) {
                Text(verbatim: "Is this right?")
                    .bold()
                Text(verbatim: "This model has not been verified end to end, so its name and controls may be off.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button(action: dismiss) { Text(verbatim: "Close") }
                }
                .controlSize(.small)
            }
        }
    }
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
