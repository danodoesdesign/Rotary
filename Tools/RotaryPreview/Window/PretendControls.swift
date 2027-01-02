import RotaryCore
import SwiftUI

/// What Rotary hears of the Ting's handle.
struct HandleLight: View {
    let isSqueezed: Bool

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isSqueezed ? AnyShapeStyle(.green) : AnyShapeStyle(.quaternary))
                .frame(width: 14, height: 14)
            Text(isSqueezed ? "The handle is squeezed" : "The handle is let go")
                .font(.headline)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Switches that plug pretend devices into the menu.
struct PretendControls: View {
    @Bindable var session: PreviewSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if session.model.wiredEnabled {
                Text("No device at hand? Pretend")
                    .font(.headline)
                HStack(spacing: 16) {
                    Toggle("POP Phone", isOn: $session.isPhonePluggedIn)
                    Group {
                        Button("Press its button") { session.pressButton() }
                        Button("Hold it") { session.pressButton(for: 2) }
                    }
                    .disabled(!session.isPhonePluggedIn)
                }
                .disabled(!session.model.phoneEnabled)
                HStack(spacing: 16) {
                    Toggle("Ting’s adapter", isOn: $session.isAdapterPluggedIn)
                    Button("Squeeze it and say hello", action: session.sayHello)
                        .disabled(!session.isAdapterPluggedIn)
                }
                .disabled(!session.model.tingEnabled)
            }

            if let remote = session.model.remote {
                HStack(spacing: 10) {
                    Toggle(
                        session.model.wiredEnabled ? "Bluetooth remote" : "Simulate remote",
                        isOn: Binding(get: { remote.isPretending }, set: remote.pretend))
                    .disabled(!remote.canPretend)
                    .help("Simulated presses never send keystrokes.")
                    if !session.model.wiredEnabled { Spacer(minLength: 0) }
                    Menu(session.model.wiredEnabled ? "Press a button" : "Press…") {
                        ForEach(RemoteButton.allCases) { button in
                            Button(button.name) { remote.simulate(button) }
                        }
                    }
                    .fixedSize()
                    .disabled(!remote.isPretending)
                    if !remote.canPretend {
                        Text("Using Bluetooth").foregroundStyle(.secondary)
                    }
                }
            }

            if session.model.wiredEnabled {
                Text("Real devices work as they will in Rotary. Pretend ones press no keys.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
    }
}
