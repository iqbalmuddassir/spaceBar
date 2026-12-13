import SwiftUI

struct ReviewScreen: View {
    @Environment(AppModel.self) private var model
    @Bindable var review: ReviewModel

    var body: some View {
        let visible = review.visibleFiles
        VStack(spacing: 0) {
            ScreenHeader(title: review.category.title, subtitle: subtitle, onBack: showMain, trailing: {
                IconButton(systemImage: "arrow.clockwise", label: "Rescan", isBusy: review.isScanning) {
                    review.scan()
                }
                .disabled(review.isTrashing)
            })
            toolbar
            if visible.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { file in
                            ReviewFileRow(file: file, isSelected: review.selection.contains(file.id)) {
                                review.toggle(file)
                            } onReveal: {
                                review.reveal(file)
                            }
                        }
                    }
                }
                .contentMargins(.bottom, 72)
                .scrollEdgeEffectStyle(.soft, for: .all)
            }
        }
        .overlay(alignment: .bottom) { footer }
    }

    private func showMain() {
        model.screen = .main
    }

    private var hiddenSelectionNote: String {
        let count = review.hiddenSelectionCount
        return "\(count) selected \(count == 1 ? "item is" : "items are") hidden by the filter."
    }

    private var subtitle: String {
        review.files.isEmpty ? review.summary : "\(review.summary) · \(ByteFormatting.string(from: review.totalBytes))"
    }

    private var toolbar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(review.allVisibleSelected ? "Select none" : "Select all") { review.toggleAllVisible() }
                    .keyboardShortcut("a", modifiers: .command)
                Button("Older than \(model.settings.staleDays) days") {
                    review.selectOlderThan(days: model.settings.staleDays)
                }
                Spacer(minLength: 8)
                Picker("Sort", selection: $review.sortOrder) {
                    ForEach(ReviewSortOrder.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .disabled(review.files.isEmpty || review.isTrashing)
            if !review.kindFilters.isEmpty {
                Picker("Show", selection: $review.kindFilter) {
                    Text("All \(review.files.count)").tag(ReviewableFileKind?.none)
                    ForEach(review.kindFilters) { kind in
                        Text("\(kind.pluralLabel.capitalized) \(review.count(of: kind))").tag(Optional(kind))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        .padding(.horizontal, Panel.inset)
        .padding(.bottom, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            if review.isScanning {
                ProgressView()
                Text("Looking").foregroundStyle(.secondary)
            } else if review.kindFilter != nil, !review.files.isEmpty {
                Text("Nothing of this kind.").foregroundStyle(.secondary)
                Button("Show all") { review.kindFilter = nil }.buttonStyle(.glass)
            } else {
                Text("Nothing to review.").font(.headline)
                Text(review.category.checkedLocations).font(.callout).foregroundStyle(.secondary)
                Button("Back to the list") { model.screen = .main }.buttonStyle(.glass)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Panel.inset)
    }

    @ViewBuilder
    private var footer: some View {
        if !review.selection.isEmpty || review.message != nil {
            footerCard
        }
    }

    private var footerCard: some View {
        GlassEffectContainer {
            VStack(alignment: .leading, spacing: 6) {
                if let message = review.message, review.selection.isEmpty {
                    Text(message).font(.callout)
                    HStack {
                        if !review.lastTrashed.isEmpty {
                            Button("Put back") { Task { await review.putBack() } }
                                .buttonStyle(.glass)
                        } else if review.putBackFailed {
                            Button("Open Trash") { review.openTrash() }
                                .buttonStyle(.glass)
                        }
                        Spacer()
                        Button("Back to the list") { model.screen = .main }
                            .buttonStyle(.glassProminent)
                    }
                } else if !review.selection.isEmpty {
                    if review.hiddenSelectionCount > 0 {
                        Text(hiddenSelectionNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await review.moveSelectionToTrash() }
                    } label: {
                        Text(trashLabel).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(review.isTrashing)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 18))
        }
        .padding(Panel.rowInset)
    }

    private var trashLabel: String {
        let count = review.selection.count
        let bytes = ByteFormatting.string(from: review.selectedBytes)
        return "Move \(count) \(count == 1 ? "item" : "items") to Trash · \(bytes)"
    }
}

struct ReviewFileRow: View {
    let file: ReviewableFile
    let isSelected: Bool
    let onToggle: () -> Void
    let onReveal: () -> Void
    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { isSelected }, set: { _ in onToggle() })) {
                HStack(spacing: 10) {
                    preview
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.displayName).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                        Text("\(file.subtitle) · \(RelativeAge.string(from: file.modified))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let note = file.regenerationNote {
                            Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(ByteFormatting.string(from: file.byteSize)).font(.callout.weight(.semibold)).monospacedDigit()
                }
            }
            .toggleStyle(.checkbox)
            Button(action: onReveal) {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
            .accessibilityLabel("Show \(file.displayName) in Finder")
        }
        .padding(.horizontal, Panel.inset)
        .padding(.vertical, 6)
        .help(file.folderLabel ?? file.url.path)
        .task(id: file.url) {
            guard file.kind == .screenshot else { return }
            let url = file.url
            thumbnail = await BackgroundWork.run { ThumbnailLoader.thumbnail(for: url, maxPixelSize: 96) }
        }
    }

    private var preview: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().scaledToFill()
            } else {
                Image(systemName: symbol).foregroundStyle(.secondary)
            }
        }
        .frame(width: 32, height: 32)
        .background(.fill.quaternary)
        .clipShape(.rect(cornerRadius: 6))
        .accessibilityHidden(true)
    }

    private var symbol: String {
        switch file.kind {
        case .screenshot: "photo"
        case .recording: "film"
        case .installer: "shippingbox"
        case .buildArtifact: "folder"
        }
    }
}
