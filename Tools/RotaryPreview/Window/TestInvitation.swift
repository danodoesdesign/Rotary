import SwiftUI

/// The way into the guided test, and to what the last one found.
struct TestInvitation: View {
    let session: PreviewSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Is something not heard?")
                .font(.headline)
            HStack(spacing: 12) {
                Button("Test the Ting…", action: session.openSqueezes)
                Text("Rotary doesn’t need this. It records what your Mac hears.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
