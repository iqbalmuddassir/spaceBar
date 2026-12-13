import AppKit
import Observation

@MainActor
@Observable
final class ReviewModel: Identifiable {
    let category: ReviewCategory
    private(set) var files: [ReviewableFile] = []
    private(set) var isScanning = false
    private(set) var isTrashing = false
    private(set) var lastScan: Date?
    private(set) var lastTrashed: [TrashedItem] = []
    private(set) var message: String?
    private(set) var putBackFailed = false
    var selection: Set<URL> = []
    var sortOrder: ReviewSortOrder = .largest
    var kindFilter: ReviewableFileKind?

    @ObservationIgnored private let engine: CleanupEngine
    @ObservationIgnored private let history: CleanHistory
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var scanTask: Task<Void, Never>?

    init(
        category: ReviewCategory,
        engine: CleanupEngine,
        history: CleanHistory,
        now: @escaping () -> Date = Date.init
    ) {
        self.category = category
        self.engine = engine
        self.history = history
        self.now = now
    }

    nonisolated var id: ReviewCategory {
        category
    }

    var visibleFiles: [ReviewableFile] {
        files.filter { kindFilter == nil || $0.kind == kindFilter }.sorted(by: sortOrder.areInIncreasingOrder)
    }

    var selectedFiles: [ReviewableFile] {
        files.filter { selection.contains($0.id) }
    }

    var totalBytes: UInt64 {
        files.reduce(0) { $0 + $1.byteSize }
    }

    var selectedBytes: UInt64 {
        selectedFiles.reduce(0) { $0 + $1.byteSize }
    }

    var kindFilters: [ReviewableFileKind] {
        category.kinds.count > 1 ? category.kinds : []
    }

    func count(of kind: ReviewableFileKind) -> Int {
        files.filter { $0.kind == kind }.count
    }

    var summary: String {
        guard !files.isEmpty else { return "None found" }
        return category.kinds.compactMap { kind in
            let matching = files.filter { $0.kind == kind }
            guard !matching.isEmpty else { return nil }
            return "\(matching.count) \(matching.count == 1 ? kind.label.lowercased() : kind.pluralLabel)"
        }.joined(separator: ", ")
    }

    var hiddenSelectionCount: Int {
        selection.count - visibleFiles.filter { selection.contains($0.id) }.count
    }

    var allVisibleSelected: Bool {
        let visible = visibleFiles
        return !visible.isEmpty && visible.allSatisfy { selection.contains($0.id) }
    }

    func isStale(maxAge: TimeInterval) -> Bool {
        guard let lastScan else { return true }
        return now().timeIntervalSince(lastScan) > maxAge
    }

    func scan() {
        scanTask?.cancel()
        isScanning = true
        scanTask = Task {
            let found = await engine.scan(category)
            guard !Task.isCancelled else { return }
            files = found.filter { FileIdentity($0.url) == $0.identity }
            selection.formIntersection(found.map(\.id))
            lastScan = now()
            isScanning = false
        }
    }

    func waitForScan() async {
        await scanTask?.value
    }

    func clear() {
        scanTask?.cancel()
        dismissMessage()
        files = []
        selection = []
        isScanning = false
        lastScan = nil
    }

    func forgetTrashed(_ items: Set<TrashedItem>) {
        lastTrashed.removeAll(where: items.contains)
    }

    func dismissMessage() {
        message = nil
        putBackFailed = false
    }

    func toggle(_ file: ReviewableFile) {
        dismissMessage()
        if selection.remove(file.id) == nil {
            selection.insert(file.id)
        }
    }

    func toggleAllVisible() {
        dismissMessage()
        let visible = visibleFiles.map(\.id)
        if allVisibleSelected {
            selection.subtract(visible)
        } else {
            selection.formUnion(visible)
        }
    }

    func selectOlderThan(days: Int) {
        dismissMessage()
        let cutoff = now().addingTimeInterval(-Double(days) * RelativeAge.day)
        selection = Set(visibleFiles.filter { $0.modified < cutoff }.map(\.id))
    }

    func reveal(_ file: ReviewableFile) {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    func moveSelectionToTrash() async {
        let chosen = selectedFiles
        guard !chosen.isEmpty, !isTrashing else { return }
        isTrashing = true
        let trashed = await engine.moveToTrash(chosen)
        let moved = Set(trashed.map(\.original))
        files.removeAll { moved.contains($0.url) }
        selection.subtract(moved)
        lastTrashed = trashed
        putBackFailed = false
        isTrashing = false
        history.record(HistoryEntry(date: now(), freedBytes: 0, names: [category.title], trashed: trashed))
        message = Self.trashMessage(moved: trashed.count, failed: chosen.count - trashed.count)
    }

    static func trashMessage(moved: Int, failed: Int) -> String {
        let items = { (count: Int) in count == 1 ? "1 item" : "\(count) items" }
        if failed == 0 {
            return "Moved \(items(moved)) to the Trash."
        }
        if moved == 0 {
            return "Nothing was moved. These files changed since the scan. Rescan, then try again."
        }
        let stayed = "\(items(failed)) changed since the scan and stayed where they were."
        return "Moved \(items(moved)) to the Trash. \(stayed)"
    }

    func putBack() async {
        guard !lastTrashed.isEmpty else { return }
        let restored = await engine.putBack(lastTrashed)
        history.removeTrashed(Set(restored))
        lastTrashed.removeAll(where: restored.contains)
        putBackFailed = !lastTrashed.isEmpty
        lastTrashed = []
        message = !putBackFailed
            ? "Put back \(restored.count) \(restored.count == 1 ? "item" : "items")."
            : "Some items could not be put back. Open the Trash to put them back from Finder."
        scan()
    }

    func openTrash() {
        NSWorkspace.shared.open(SystemCommands.trashURL)
    }
}
