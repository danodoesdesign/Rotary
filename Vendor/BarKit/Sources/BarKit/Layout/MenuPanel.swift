import SwiftUI

/// The root layout of a menu bar app's menu: a fixed-width column with the
/// header at the top, an optional hero control under it, then the sections and
/// footer, each behind an inset divider.
///
/// Slots, top to bottom:
/// - `header`: the status row, at the content inset.
/// - `hero`: a primary control such as a slider, at the content inset. No
///   divider above it.
/// - `sections`: each top-level child (including the children of an `if` or a
///   `ForEach`) is preceded by a `MenuDivider` and sits at the row inset unless
///   it asks for `.content` with `menuSectionInset(_:)`.
/// - `footer`: the action rows, behind one more divider, at the row inset.
/// - `takeover`: when this builder yields any view, it replaces the hero,
///   sections, and footer under the header: a flow that needs the whole menu
///   for a moment. It grows out of the top, and the normal slots fade back in
///   when it ends.
///
/// The menu's window is as tall as its content, so a short takeover pulls the
/// window up and away from the pointer. Pass `keepsHeightDuringTakeover: true`
/// to hold the panel at the height it had; the takeover can then read
/// `menuTakeoverHeight` from the environment to fill the space.
public struct MenuPanel<Header: View, Hero: View, Sections: View, Footer: View, Takeover: View>: View {
    private let header: Header
    private let hero: Hero
    private let sections: Sections
    private let footer: Footer
    private let takeover: Takeover
    private let keepsHeightDuringTakeover: Bool

    /// The panel's height when its normal slots were last showing.
    @State private var panelHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0

    public init(
        keepsHeightDuringTakeover: Bool = false,
        @ViewBuilder header: () -> Header,
        @ViewBuilder hero: () -> Hero = { EmptyView() },
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder footer: () -> Footer = { EmptyView() },
        @ViewBuilder takeover: () -> Takeover = { EmptyView() }
    ) {
        self.keepsHeightDuringTakeover = keepsHeightDuringTakeover
        self.header = header()
        self.hero = hero()
        self.sections = sections()
        self.footer = footer()
        self.takeover = takeover()
    }

    public var body: some View {
        // Read here, not in the closure below, so a new height redraws the panel.
        let heldHeight = keepsHeightDuringTakeover && panelHeight > 0 ? panelHeight : nil
        let chrome = headerHeight + MenuTheme.Metrics.sectionSpacing + MenuTheme.Metrics.verticalInset * 2
        Group(subviews: takeover) { takeoverSubviews in
            let hasTakeover = !takeoverSubviews.isEmpty
            VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
                header
                    .padding(.horizontal, MenuTheme.Metrics.contentInset)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        headerHeight = $0
                    }

                if hasTakeover {
                    VStack(alignment: .leading, spacing: MenuTheme.Metrics.sectionSpacing) {
                        ForEach(takeoverSubviews) { subview in
                            subview
                        }
                    }
                    .padding(.horizontal, MenuTheme.Metrics.contentInset)
                    .transition(MenuTheme.Motion.trayTransition(anchor: .top))
                } else {
                    Group {
                        heroSlot
                        sectionsSlot
                        footerSlot
                    }
                    .transition(.opacity)
                }
            }
            .padding(.vertical, MenuTheme.Metrics.verticalInset)
            .frame(width: MenuTheme.Metrics.width)
            .animation(MenuTheme.Motion.reveal, value: hasTakeover)
            .frame(minHeight: hasTakeover ? heldHeight : nil, alignment: .top)
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: { height in
                if !hasTakeover { panelHeight = height }
            }
        }
        // Outside the group: its subviews don't see an environment set within.
        .environment(\.menuTakeoverHeight, heldHeight.map { max($0 - chrome, 0) })
    }

    private var heroSlot: some View {
        Group(subviews: hero) { subviews in
            ForEach(subviews) { subview in
                subview
                    .padding(.horizontal, MenuTheme.Metrics.contentInset)
            }
        }
    }

    private var sectionsSlot: some View {
        Group(subviews: sections) { subviews in
            ForEach(subviews) { subview in
                MenuDivider()
                subview
                    .padding(.horizontal, subview.containerValues.menuSectionInset.horizontalInset)
            }
        }
    }

    private var footerSlot: some View {
        Group(subviews: footer) { subviews in
            if !subviews.isEmpty {
                MenuDivider()
                ForEach(subviews) { subview in
                    subview
                        .padding(.horizontal, subview.containerValues.menuSectionInset.horizontalInset)
                }
            }
        }
    }
}

extension EnvironmentValues {
    /// The height a `MenuPanel` keeps free for its takeover while it holds the
    /// menu's height steady. Nil when it does not, or before the panel has
    /// shown its normal slots, so `.frame(height:)` leaves the takeover its own
    /// height.
    @Entry public var menuTakeoverHeight: CGFloat?
}

#Preview("Full panel") {
    MenuPanel {
        Text(verbatim: "Header")
            .font(MenuTheme.Typography.title)
    } hero: {
        Text(verbatim: "Hero control")
    } sections: {
        Button(action: {}) { Text(verbatim: "First section row") }
            .buttonStyle(.menuRow)
        Button(action: {}) { Text(verbatim: "Second section row") }
            .buttonStyle(.menuRow)
    } footer: {
        VStack(spacing: 0) {
            Button(action: {}) { Text(verbatim: "Refresh") }
            Button(action: {}) { Text(verbatim: "Quit") }
        }
        .buttonStyle(.menuRow)
    }
    .padding()
}

#Preview("Takeover") {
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
        GlassPanel {
            Text(verbatim: "A flow that takes over the menu")
                .frame(maxWidth: .infinity)
        }
    }
    .padding()
}

#Preview("Takeover that keeps the height") {
    struct Panel: View {
        @State private var showsTakeover = false

        var body: some View {
            MenuPanel(keepsHeightDuringTakeover: true) {
                Toggle(isOn: $showsTakeover) { Text(verbatim: "Takeover") }
            } sections: {
                ForEach(["One", "Two", "Three", "Four"], id: \.self) { name in
                    Text(name)
                }
            } takeover: {
                if showsTakeover {
                    Text(verbatim: "Takeover")
                }
            }
        }
    }
    return Panel()
        .padding()
}

#Preview("Conditional sections") {
    struct Panel: View {
        @State private var showsExtra = true
        @State private var showsTakeover = false

        var body: some View {
            MenuPanel {
                Toggle(isOn: $showsExtra) { Text(verbatim: "Extra section") }
                Toggle(isOn: $showsTakeover) { Text(verbatim: "Takeover") }
            } sections: {
                Text(verbatim: "Always here")
                if showsExtra {
                    Text(verbatim: "Only sometimes")
                }
                ForEach(["One", "Two"], id: \.self) { name in
                    Text(name)
                }
            } takeover: {
                if showsTakeover {
                    Text(verbatim: "Takeover")
                }
            }
        }
    }
    return Panel()
        .padding()
}
