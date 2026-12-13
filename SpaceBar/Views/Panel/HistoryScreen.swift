import SwiftUI

struct HistoryScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "History", subtitle: subtitle) {
                model.screen = .main
            }
            if let notice = model.historyNotice {
                Text(notice)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))
                    .padding(.horizontal, Panel.inset)
            }
            ScrollView {
                RecentHistory(limit: nil)
                    .padding(Panel.inset)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
    }

    private var subtitle: String? {
        guard let first = model.history.firstDate else { return nil }
        let total = ByteFormatting.string(from: model.history.totalBytes)
        return "\(total) since \(first.formatted(.dateTime.day().month(.wide)))"
    }
}

struct RecentHistory: View {
    @Environment(AppModel.self) private var model
    let limit: Int?

    var body: some View {
        let entries = limit.map { Array(model.history.entries.prefix($0)) } ?? model.history.entries
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("HISTORY").font(.caption2.weight(.semibold)).tracking(0.4).foregroundStyle(.secondary)
                Spacer()
                if limit != nil, model.history.entries.count > entries.count {
                    Button("See all") { model.screen = .history }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tint)
                }
            }
            .padding(.bottom, 6)
            if entries.isEmpty {
                Text("Nothing cleaned yet.").foregroundStyle(.secondary).padding(.vertical, 8)
            }
            ForEach(entries) { entry in
                HistoryRow(entry: entry)
                Divider()
            }
            Text("History stays on this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
        }
    }
}

private struct HistoryRow: View {
    @Environment(AppModel.self) private var model
    let entry: HistoryEntry

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(when).fontWeight(.semibold)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Text(ByteFormatting.string(from: entry.totalBytes)).fontWeight(.semibold).monospacedDigit()
            if !entry.trashed.isEmpty {
                Button("Put back") {
                    Task { await model.putBack(entry) }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 8)
    }

    private var when: String {
        let text = entry.date.formatted(.relative(presentation: .named))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private var detail: String {
        let names = entry.names.joined(separator: ", ")
        guard !entry.trashed.isEmpty else { return names }
        return "\(names). \(entry.trashed.count) in the Trash."
    }
}
