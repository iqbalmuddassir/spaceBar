import SwiftUI

struct OutcomeScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let outcome = model.cleanup.outcome {
            VStack(spacing: 14) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        summary(outcome)
                        if !outcome.failures.isEmpty {
                            failures(outcome)
                        }
                        if !outcome.trashed.isEmpty || outcome.putBackFailed {
                            trashed(outcome)
                        }
                        RecentHistory(limit: 3)
                    }
                    .padding(Panel.inset)
                }
                .scrollEdgeEffectStyle(.soft, for: .all)
                Button {
                    model.cleanup.outcome = nil
                } label: {
                    Text("Back to the list").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .padding([.horizontal, .bottom], Panel.inset)
            }
        }
    }

    private func summary(_ outcome: CleanOutcome) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Cleaned \(outcome.cleanedCount) of \(outcome.attempted) \(outcome.attempted == 1 ? "item" : "items")")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(headline(outcome))
                .font(.largeTitle.weight(.bold))
                .contentTransition(.numericText())
            if let snapshot = model.disk.snapshot {
                Text("\(ByteFormatting.string(from: snapshot.freeBytes)) free now.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.fill.quaternary, in: .rect(cornerRadius: 16))
    }

    private func failures(_ outcome: CleanOutcome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(outcome.failures) { failure in
                VStack(alignment: .leading, spacing: 2) {
                    Text(failure.name).fontWeight(.semibold)
                    Text(failure.message).font(.callout).foregroundStyle(.secondary)
                }
            }
            Button(retryLabel(outcome.failures)) {
                Task { await model.cleanup.retryFailures() }
            }
            .buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))
    }

    private func trashed(_ outcome: CleanOutcome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if outcome.putBackFailed {
                Text("Some items could not be put back. Open the Trash and use Put Back in Finder.")
                Button("Open Trash") { NSWorkspace.shared.open(SystemCommands.trashURL) }
                    .buttonStyle(.glass)
            } else {
                HStack {
                    Text(trashNote(outcome))
                    Spacer(minLength: 8)
                    Button("Put back") {
                        Task { await model.cleanup.putBack() }
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.blue.opacity(0.1), in: .rect(cornerRadius: 12))
    }

    private func headline(_ outcome: CleanOutcome) -> String {
        if outcome.freedBytes > 0 {
            return "Freed \(ByteFormatting.string(from: outcome.freedBytes))"
        }
        if !outcome.trashed.isEmpty {
            return "Moved \(ByteFormatting.string(from: outcome.trashedBytes)) to the Trash"
        }
        return outcome.cleanedCount > 0 ? "Cleaned" : "Nothing was cleaned"
    }

    private func retryLabel(_ failures: [CleanOutcome.Failure]) -> String {
        failures.count == 1 ? "Retry \(failures[0].name)" : "Retry \(failures.count) items"
    }

    private func trashNote(_ outcome: CleanOutcome) -> String {
        let count = outcome.trashed.count
        let bytes = ByteFormatting.string(from: outcome.trashedBytes)
        return "\(count) \(count == 1 ? "item is" : "items are") in the Trash. Empty it to free \(bytes)."
    }
}
