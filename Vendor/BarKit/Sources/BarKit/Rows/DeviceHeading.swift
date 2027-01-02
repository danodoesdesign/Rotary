import SwiftUI

/// A compact header for a grid. The status gets the entire column width
/// even when several controls sit alongside the name.
public struct DeviceHeading<Controls: View>: View {
    private let name: String
    private let fullName: String
    private let status: String
    private let controls: Controls
    @State private var expanded = false

    public init(_ name: String, fullName: String, status: String, @ViewBuilder controls: () -> Controls) {
        self.name = name
        self.fullName = fullName
        self.status = status
        self.controls = controls()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: MenuTheme.Metrics.headerLabelSpacing) {
            HStack(spacing: 3) {
                Button { expanded.toggle() } label: {
                    Text(verbatim: name).font(MenuTheme.Typography.title).lineLimit(1).minimumScaleFactor(0.9)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color(nsColor: .labelColor))
                .help(fullName)
                .accessibilityHint(Text(verbatim: fullName))
                .onHover { if !$0 { expanded = false } }
                Spacer(minLength: 0)
                controls
            }
            .frame(minHeight: 24)
            Text(verbatim: expanded ? fullName : status)
                .font(MenuTheme.Typography.status)
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: fullName) { expanded = false }
        .onDisappear { expanded = false }
    }
}

public struct BluetoothButton: View {
    let label: String
    let action: () -> Void

    public init(_ label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            BluetoothMark()
                .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
                .frame(width: 8, height: 14)
                .foregroundStyle(.tint)
                .frame(width: 24, height: 20)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(Text(verbatim: label))
    }
}

public struct DevicePressBadge: View {
    private let title: String
    public init(_ title: String) { self.title = title }

    public var body: some View {
        Text(verbatim: title)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor), in: .capsule)
            .overlay { Capsule().strokeBorder(.primary.opacity(0.12)) }
            .padding(MenuTheme.Metrics.sectionSpacing)
            .accessibilityLabel(Text(verbatim: "Pressed \(title)"))
    }
}

private struct BluetoothMark: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.height * 0.23))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.height * 0.74))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.height * 0.26))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.height * 0.77))
        }
    }
}
