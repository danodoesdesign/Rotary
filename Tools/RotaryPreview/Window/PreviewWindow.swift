import SwiftUI

/// The preview's one window: Rotary's menu beside everything it can show, or
/// the guided test.
struct PreviewWindow: View {
    @Bindable var session: PreviewSession

    var body: some View {
        Group {
            switch session.page {
            case .menu: MenuPage(session: session)
            case .squeezes: SqueezeTestPage(test: session.squeezes, onOther: session.openTest, onClose: session.closeSqueezes)
            case .test: TingTestPage(test: session.test, onClose: session.closeTest)
            }
        }
        .frame(width: session.page == .menu && !session.model.wiredEnabled ? 460 : 1000, height: 720)
        .navigationSubtitle(PreviewIdentity.build ?? "")
        .preferredColorScheme(session.appearance.colourScheme)
    }
}
