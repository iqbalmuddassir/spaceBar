import SwiftUI

struct AccessPromptCard: View {
    @Environment(AppModel.self) private var model
    let prompt: AccessPrompt

    var body: some View {
        OverlayCard(onDismiss: nil) {
            Label(title, systemImage: "lock.shield")
                .font(.title3.weight(.bold))
            Text(message)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    Text("\(index + 1). \(step)").font(.callout)
                }
            }
            HStack {
                Button("Not now") { model.cleanup.accessPrompt = nil }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Open System Settings") {
                    SystemCommands.openPrivacySettings(prompt == .fullDiskAccess ? .fullDiskAccess : .automation)
                    model.cleanup.accessPrompt = nil
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var title: String {
        prompt == .fullDiskAccess ? "Full Disk Access needed" : "Finder access needed"
    }

    private var message: String {
        prompt == .fullDiskAccess
            ? "macOS blocked SpaceBar from removing some caches."
            : "SpaceBar asks Finder to empty the Trash, so the Trash stays in sync."
    }

    private var steps: [String] {
        prompt == .fullDiskAccess
            ? ["Open Full Disk Access in System Settings.", "Turn on SpaceBar.", "Come back and clean again."]
            : ["Open Automation in System Settings.", "Under SpaceBar, turn on Finder.", "Come back and clean again."]
    }
}

struct PrimerCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        OverlayCard(onDismiss: nil) {
            Text("Before you start").font(.title3.weight(.bold))
            VStack(alignment: .leading, spacing: 10) {
                tier(.rebuilds, "Caches your tools rebuild on their own. Old ones are ticked for you.")
                tier(.trash, "Your own files. They go to the Trash, so you can put them back.")
                tier(.permanent, "Gone for good. Never ticked for you, and you confirm each one.")
            }
            Text("Some caches need Full Disk Access. You can turn it on now or when SpaceBar asks.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open Full Disk Access") {
                    SystemCommands.openPrivacySettings(.fullDiskAccess)
                }
                .buttonStyle(.glass)
                Spacer()
                Button("Continue") { model.finishPrimer() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func tier(_ tier: DeleteTier, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tier.title).fontWeight(.semibold).foregroundStyle(tier.tint)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}
