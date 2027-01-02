import BarKit
import RotaryUI
import SwiftUI

/// The wired simulator and model gallery share a pane. With wired hardware
/// off, the menu and optional simulation control fit in one column.
struct MenuPage: View {
    @Bindable var session: PreviewSession

    var body: some View {
        let wired = session.model.wiredEnabled
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    MenuContentView(model: session.model, appName: PreviewIdentity.name)
                        .menuPreviewCard()
                    if !wired, session.model.remote?.canPretend == true {
                        PretendControls(session: session)
                            .frame(width: MenuTheme.Metrics.width)
                    }
                }
                .padding(EdgeInsets(top: 24, leading: 28, bottom: wired ? 36 : 24, trailing: wired ? 32 : 28))
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(wired ? .top : .center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: wired ? 380 : 460)

            if wired {
                VStack(alignment: .leading, spacing: 24) {
                    if session.model.device == .ting {
                        HandleLight(isSqueezed: session.model.press.isHeld)
                    }
                    PretendControls(session: session)
                    EveryState()
                    TestInvitation(session: session)
                    Spacer(minLength: 0)
                }
                .padding(EdgeInsets(top: 24, leading: 0, bottom: 24, trailing: 28))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wired ? .topLeading : .top)
        .toolbar {
            Picker("Appearance", selection: $session.appearance) {
                ForEach(PreviewSession.Appearance.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}
