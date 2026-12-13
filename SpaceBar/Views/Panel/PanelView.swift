import SwiftUI

struct PanelView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            screen
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .opacity
                ))
            overlays
        }
        .frame(width: StatusItemController.panelSize.width, height: StatusItemController.panelSize.height)
        .glassEffect(.regular, in: .rect(cornerRadius: Panel.cornerRadius))
        .clipShape(.rect(cornerRadius: Panel.cornerRadius))
        .animation(.panel(reduceMotion), value: model.screen)
        .animation(.panel(reduceMotion), value: model.cleanup.outcome != nil)
        .animation(.panel(reduceMotion), value: model.cleanup.isConfirming)
        .animation(.panel(reduceMotion), value: model.cleanup.accessPrompt)
        .animation(.panel(reduceMotion), value: model.showPrimer)
    }

    @ViewBuilder
    private var screen: some View {
        switch model.screen {
        case .main:
            if model.cleanup.outcome != nil {
                OutcomeScreen()
            } else {
                MainScreen()
            }
        case let .review(category):
            if let review = model.review(category) {
                ReviewScreen(review: review)
            }
        case .settings:
            SettingsScreen()
        case .history:
            HistoryScreen()
        }
    }

    @ViewBuilder
    private var overlays: some View {
        if model.cleanup.isConfirming {
            ConfirmSheet()
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
        if let prompt = model.cleanup.accessPrompt {
            AccessPromptCard(prompt: prompt)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
        if model.showPrimer {
            PrimerCard()
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }
}
