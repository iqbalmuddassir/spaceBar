import SwiftUI

struct MainScreen: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingQuit = false

    private var cleanup: CleanupModel {
        model.cleanup
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            DiskCard()
                .padding(.horizontal, Panel.inset)
            PrimaryAction()
                .padding(.horizontal, Panel.inset)
                .padding(.top, 12)
            ScrollView {
                CleanupList()
            }
            .contentMargins(.bottom, 64)
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
        .overlay(alignment: .bottom) { footer }
        .confirmationDialog("Cleaning is still running. Quit anyway?", isPresented: $isConfirmingQuit) {
            Button("Quit", role: .destructive) { NSApplication.shared.terminate(nil) }
            Button("Keep cleaning", role: .cancel) { }
        } message: {
            Text("Items already being removed will finish first.")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            Text("SpaceBar").font(.headline)
            Spacer()
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    IconButton(systemImage: "clock.arrow.circlepath", label: "History") {
                        model.screen = .history
                    }
                    IconButton(systemImage: "arrow.clockwise", label: "Rescan", isBusy: cleanup.isScanning) {
                        model.rescanEverything()
                    }
                    .disabled(model.isBusy)
                }
            }
        }
        .padding(.horizontal, Panel.inset)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var footer: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                FreshnessLabel()
                Spacer()
                IconButton(systemImage: "gearshape", label: "Settings") {
                    model.screen = .settings
                }
                Button("Quit") {
                    if model.isBusy {
                        isConfirmingQuit = true
                    } else {
                        NSApplication.shared.terminate(nil)
                    }
                }
                .buttonStyle(.glass)
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: .capsule)
        }
        .padding(.horizontal, Panel.rowInset)
        .padding(.bottom, Panel.rowInset)
    }
}

struct FreshnessLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            Text(text(now: context.date))
                .font(.caption)
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
    }

    private func text(now: Date) -> String {
        switch model.cleanup.activity {
        case let .scanning(done, total):
            return total > 0 ? "Scanning \(done) of \(total)" : "Looking for caches"
        case let .cleaning(done, total, _):
            return "Cleaning \(done + 1) of \(total)"
        case .idle:
            guard let lastScan = model.cleanup.lastScan else { return "" }
            return "Updated \(RelativeAge.string(from: lastScan, now: now))"
        }
    }
}

struct DiskCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let snapshot = model.disk.snapshot {
                let level = model.settings.level(forFreeFraction: snapshot.freeFraction)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(ByteFormatting.string(from: snapshot.freeBytes)) free")
                        .font(.title2.weight(.semibold))
                        .contentTransition(.numericText())
                    Spacer()
                    Text("of \(ByteFormatting.string(from: snapshot.totalBytes))")
                        .foregroundStyle(.secondary)
                }
                UsageBar(snapshot: snapshot, rebuilds: model.cleanup.bytes(in: .rebuilds), review: reviewable)
                HStack(spacing: 14) {
                    Label(level.label, systemImage: "circle.fill")
                        .foregroundStyle(level.color)
                    legend(model.cleanup.bytes(in: .rebuilds), "rebuilds itself", .green)
                    legend(reviewable, "your files", .blue)
                }
                .font(.caption)
                .labelStyle(DotLabelStyle())
            } else {
                Text("Reading disk").foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.fill.quaternary, in: .rect(cornerRadius: 16))
    }

    private var reviewable: UInt64 {
        model.cleanup.bytes(in: .trash) + model.reviewBytes
    }

    @ViewBuilder
    private func legend(_ bytes: UInt64, _ text: String, _ color: Color) -> some View {
        if bytes > 0 {
            Label {
                Text("\(Text(ByteFormatting.string(from: bytes)).fontWeight(.semibold).foregroundStyle(color)) \(text)")
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "circle.fill").foregroundStyle(color)
            }
        }
    }
}

private struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 6))
            configuration.title
        }
    }
}

private struct UsageBar: View {
    let snapshot: DiskSnapshot
    let rebuilds: UInt64
    let review: UInt64

    var body: some View {
        GeometryReader { proxy in
            let total = Double(max(snapshot.totalBytes, 1))
            let width = proxy.size.width
            let rebuildWidth = width * Double(min(rebuilds, snapshot.usedBytes)) / total
            let reviewWidth = width * Double(min(review, snapshot.usedBytes)) / total
            let usedWidth = max(0, width * Double(snapshot.usedBytes) / total - rebuildWidth - reviewWidth)
            HStack(spacing: 0) {
                Rectangle().fill(.secondary.opacity(0.6)).frame(width: usedWidth)
                Rectangle().fill(.green).frame(width: rebuildWidth)
                Rectangle().fill(.blue).frame(width: reviewWidth)
                Spacer(minLength: 0)
            }
            .background(.fill.tertiary)
            .clipShape(.capsule)
        }
        .frame(height: 10)
        .accessibilityElement()
        .accessibilityLabel("Disk usage")
        .accessibilityValue(
            "\(ByteFormatting.string(from: snapshot.usedBytes)) used, "
                + "\(ByteFormatting.string(from: rebuilds)) rebuilds itself, "
                + "\(ByteFormatting.string(from: review)) your files"
        )
    }
}

struct PrimaryAction: View {
    @Environment(AppModel.self) private var model

    private var cleanup: CleanupModel {
        model.cleanup
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch cleanup.activity {
            case let .cleaning(done, total, name):
                ProgressView(value: Double(done), total: Double(max(total, 1))) {
                    Text("Cleaning \(done + 1) of \(total): \(name)")
                        .font(.callout)
                }
                .tint(.accentColor)
            case .scanning where cleanup.visibleRows.isEmpty:
                ProgressView {
                    Text("Looking for space you can free").font(.callout)
                }
                .progressViewStyle(.linear)
            default:
                button
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var button: some View {
        let selection = cleanup.selection
        if !selection.isEmpty {
            Button {
                cleanup.isConfirming = true
            } label: {
                Text(cleanLabel(selection)).frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(model.isBusy)
        } else if !cleanup.rows(in: .rebuilds).isEmpty {
            Button {
                cleanup.selectRebuildable()
            } label: {
                Text("Select caches · \(ByteFormatting.string(from: cleanup.bytes(in: .rebuilds)))")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        } else if !cleanup.rows(in: .trash).isEmpty {
            Button {
                cleanup.setAllSelected(true)
            } label: {
                Text("Select your files · \(ByteFormatting.string(from: cleanup.bytes(in: .trash)))")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        } else {
            Button {
                model.rescanEverything()
            } label: {
                Text("Rescan").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .disabled(cleanup.isScanning)
        }
    }

    private var note: String? {
        cleanup.heldBackSummary
    }

    private func cleanLabel(_ selection: [CleanupRow]) -> String {
        let bytes = selection.reduce(0) { $0 + $1.measurement.bytes }
        if bytes > 0 {
            return "Clean \(ByteFormatting.string(from: bytes))"
        }
        return "Clean \(selection.count) \(selection.count == 1 ? "item" : "items")"
    }
}
