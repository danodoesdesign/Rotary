import AppKit
import SwiftUI

/// Preset menu-bar symbols plus an "…" choice that accepts any SF Symbol name
/// or a glyph pasted from the SF Symbols app.
///
/// Generic on purpose: the host passes the presets, the current symbol, and a
/// closure that validates and stores a new one (returning `false` when the
/// input is neither a known symbol nor a pasted glyph), so this stays free of
/// any one app's model and reusable across menu-bar apps.
public struct MenuBarIconPicker: View {
    private let title: String
    private let subtitle: String
    private let presets: [String]
    private let current: MenuBarSymbol
    private let apply: (String) -> Bool

    @State private var isEnteringCustom = false
    @State private var customInput = ""
    @State private var rejected = false

    public init(
        title: String = "Menu bar icon",
        subtitle: String = "Pick a preset or choose any SF Symbol.",
        presets: [String],
        current: MenuBarSymbol,
        apply: @escaping (String) -> Bool
    ) {
        self.title = title
        self.subtitle = subtitle
        self.presets = presets
        self.current = current
        self.apply = apply
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { symbol in
                    IconChoiceButton(
                        systemImage: symbol,
                        accessibilityLabel: symbol,
                        isSelected: !isEnteringCustom && current == .name(symbol)
                    ) {
                        choosePreset(symbol)
                    }
                }
                IconChoiceButton(
                    systemImage: "ellipsis",
                    accessibilityLabel: "Custom symbol",
                    isSelected: isEnteringCustom || usesCustomSymbol
                ) {
                    toggleCustomEntry()
                }
            }

            if isEnteringCustom {
                HStack(spacing: 6) {
                    TextField("Paste a symbol or type its name", text: $customInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .onSubmit(applyCustom)
                    Button("Use", action: applyCustom)
                        .controlSize(.small)
                        .disabled(customInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Find…", action: openSFSymbols)
                        .controlSize(.small)
                        .help("Open the SF Symbols app, or its download page if it is not installed")
                }
                Text(
                    rejected
                        ? "That is not an SF Symbol. Copy one from the SF Symbols app (Copy Symbol or Copy Name) and paste it here."
                        : "Copy any symbol or its name from the SF Symbols app and paste it here."
                )
                .font(.footnote)
                .foregroundStyle(rejected ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var usesCustomSymbol: Bool {
        switch current {
        case .name(let name):
            !presets.contains(name)
        case .glyph:
            true
        }
    }

    private func choosePreset(_ symbol: String) {
        _ = apply(symbol)
        isEnteringCustom = false
        rejected = false
    }

    private func toggleCustomEntry() {
        if !isEnteringCustom, usesCustomSymbol, case .name(let name) = current {
            customInput = name
        }
        isEnteringCustom.toggle()
        rejected = false
    }

    private func applyCustom() {
        if apply(customInput) {
            rejected = false
            isEnteringCustom = false
        } else {
            rejected = true
        }
    }

    /// The SF Symbols app if installed, otherwise Apple's download page.
    private func openSFSymbols() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.SFSymbols") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        } else if let url = URL(string: "https://developer.apple.com/sf-symbols/") {
            NSWorkspace.shared.open(url)
        }
    }
}

#Preview {
    @Previewable @State var current = MenuBarSymbol.name("phone.fill")
    MenuBarIconPicker(
        presets: ["phone.fill", "phone", "teletype", "candybarphone", "cup.and.saucer.fill"],
        current: current,
        apply: { input in
            guard let symbol = MenuBarSymbol(userInput: input) else { return false }
            current = symbol
            return true
        }
    )
    .frame(width: MenuTheme.Metrics.width)
    .padding()
}
