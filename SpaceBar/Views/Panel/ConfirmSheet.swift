import SwiftUI

struct ConfirmSheet: View {
    @Environment(AppModel.self) private var model
    @State private var acknowledgesPermanent = false

    private var cleanup: CleanupModel {
        model.cleanup
    }

    var body: some View {
        let selection = cleanup.selection
        OverlayCard(onDismiss: cancel) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Clean \(Self.bytes(selection))?").font(.title3.weight(.bold))
                Text("\(selection.count) \(selection.count == 1 ? "item" : "items"). Here is what happens to each.")
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(DeleteTier.allCases, id: \.self) { tier in
                        let rows = selection.filter { $0.target.tier == tier }
                        if !rows.isEmpty {
                            group(tier, rows)
                        }
                    }
                }
            }
            .frame(maxHeight: 360)
            .fixedSize(horizontal: false, vertical: true)
            buttons(selection)
        }
    }

    private func cancel() {
        cleanup.isConfirming = false
    }

    private func group(_ tier: DeleteTier, _ rows: [CleanupRow]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tier.outcomeTitle).fontWeight(.semibold).foregroundStyle(tier.tint)
                Spacer()
                Text(Self.bytes(rows)).fontWeight(.semibold).monospacedDigit()
            }
            ForEach(rows) { row in
                HStack {
                    Text(row.target.name)
                    Spacer()
                    Text(row.sizeLabel).monospacedDigit()
                }
                .foregroundStyle(.secondary)
                if tier == .permanent {
                    Text(row.target.note).font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(openApps(rows), id: \.self) { app in
                Text("\(app) is open. Quit it first so nothing is in use.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if tier == .permanent {
                Toggle(
                    rows.count == 1 ? "I understand this cannot be undone" : "I understand these cannot be undone",
                    isOn: $acknowledgesPermanent
                )
                .toggleStyle(.checkbox)
                .font(.caption.weight(.semibold))
            }
        }
        .padding(12)
        .background(tier.tint.opacity(0.1), in: .rect(cornerRadius: 12))
    }

    @ViewBuilder
    private func buttons(_ selection: [CleanupRow]) -> some View {
        let permanent = selection.filter { $0.target.tier == .permanent }
        let others = selection.filter { $0.target.tier != .permanent }
        let includesPermanent = acknowledgesPermanent
        let needsAcknowledgement = others.isEmpty && !acknowledgesPermanent
        VStack(spacing: 8) {
            Button {
                Task { await cleanup.clean(includingPermanent: includesPermanent) }
            } label: {
                Text(primaryLabel(permanent: permanent, others: others)).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .tint(others.isEmpty ? .red : .accentColor)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(needsAcknowledgement)
            Button {
                cleanup.isConfirming = false
            } label: {
                Text("Cancel").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .keyboardShortcut(.cancelAction)
        }
    }

    private func primaryLabel(permanent: [CleanupRow], others: [CleanupRow]) -> String {
        if others.isEmpty {
            return acknowledgesPermanent
                ? "Delete \(Self.bytes(permanent)) permanently"
                : "Tick the box above to delete"
        }
        if permanent.isEmpty || acknowledgesPermanent {
            return "Clean \(Self.bytes(permanent + others))"
        }
        let skipped = permanent.count == 1 ? permanent[0].target.name : "\(permanent.count) permanent items"
        return "Clean \(Self.bytes(others)), skip \(skipped)"
    }

    private func openApps(_ rows: [CleanupRow]) -> [String] {
        Array(Set(rows.compactMap(cleanup.ownerAppName(for:)))).sorted()
    }

    private static func bytes(_ rows: [CleanupRow]) -> String {
        let total = rows.reduce(0) { $0 + $1.measurement.bytes }
        if total == 0 {
            return "\(rows.count) \(rows.count == 1 ? "item" : "items")"
        }
        return ByteFormatting.string(from: total)
    }
}
