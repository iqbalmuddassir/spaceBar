import SwiftUI

struct CleanupList: View {
    @Environment(AppModel.self) private var model

    private var cleanup: CleanupModel {
        model.cleanup
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if !cleanup.visibleRows.isEmpty {
                HStack {
                    Spacer()
                    Button(cleanup.allSelectableSelected ? "Select none" : "Select all") {
                        cleanup.setAllSelected(!cleanup.allSelectableSelected)
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.tint)
                    .accessibilityHint("Permanent items are never included")
                }
                .padding(.horizontal, Panel.inset)
                .padding(.top, 8)
            }
            ForEach(DeleteTier.allCases, id: \.self) { tier in
                section(tier)
            }
            if isEmpty {
                EmptyState()
            }
        }
    }

    private var isEmpty: Bool {
        cleanup.visibleRows.isEmpty && !cleanup.isScanning
            && model.activeReviews.allSatisfy { $0.files.isEmpty && !$0.isScanning }
    }

    @ViewBuilder
    private func section(_ tier: DeleteTier) -> some View {
        let rows = cleanup.rows(in: tier)
        let reviews = tier == .trash ? model.activeReviews.filter { $0.isScanning || !$0.files.isEmpty } : []
        if !rows.isEmpty || !reviews.isEmpty {
            SectionLabel(title: tier.title, note: tier.sectionNote, tint: tier.tint)
            ForEach(rows) { row in
                CleanupRowView(row: row)
            }
            ForEach(reviews) { review in
                ReviewSummaryRow(review: review)
            }
        }
    }
}

struct CleanupRowView: View {
    @Environment(AppModel.self) private var model
    let row: CleanupRow

    var body: some View {
        let caption = caption
        Toggle(isOn: Binding(get: { model.cleanup.isSelected(row) }, set: { _ in model.cleanup.toggle(row) })) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.target.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    Text(caption.text)
                        .font(.caption)
                        .foregroundStyle(caption.color)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Text(row.sizeLabel)
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            }
        }
        .toggleStyle(.checkbox)
        .disabled(model.isBusy)
        .padding(.horizontal, Panel.inset)
        .padding(.vertical, 6)
        .help("\(row.target.note)\n\(row.target.location)")
    }

    private var caption: (text: String, color: Color) {
        if let problem = row.problem {
            return (problem.message, .red)
        }
        if let recency = row.recency {
            let isFresh = recency.temperature(staleAfter: model.settings.staleInterval) == .hot
            return (recency.caption(staleAfter: model.settings.staleInterval), isFresh ? .orange : .secondary)
        }
        if row.target.tier == .rebuilds, row.target.autoSelect, case .paths = row.target.payload {
            return ("Age unknown, check before cleaning", .secondary)
        }
        return (row.target.location, .secondary)
    }
}

struct ReviewSummaryRow: View {
    @Environment(AppModel.self) private var model
    let review: ReviewModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: review.category.symbolName)
                .foregroundStyle(.blue)
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(review.category.title).font(.body.weight(.medium))
                Text(review.isScanning && review.files.isEmpty ? "Looking" : review.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if review.isScanning, review.files.isEmpty {
                ProgressView().controlSize(.small)
            } else {
                Text(ByteFormatting.string(from: review.totalBytes))
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
            }
            Button("Review") {
                model.screen = .review(review.category)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .disabled(review.files.isEmpty)
        }
        .padding(.horizontal, Panel.inset)
        .padding(.vertical, 6)
    }
}

private struct EmptyState: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            if hidesEverything {
                Text("Every cleanup item is turned off in Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Open Scanning settings") {
                    model.screen = .settings
                }
                .buttonStyle(.glass)
            } else {
                Text("Nothing to clean right now.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    private var hidesEverything: Bool {
        TargetCatalog.all.allSatisfy { !model.settings.isIncluded($0.id) }
            && ReviewCategory.allCases.allSatisfy { !model.settings.isIncluded($0.settingsID) }
    }
}
