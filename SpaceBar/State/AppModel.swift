import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    enum Screen: Equatable {
        case main
        case review(ReviewCategory)
        case settings
        case history
    }

    static let freshness: TimeInterval = 60

    var screen: Screen = .main
    var showPrimer = false
    private(set) var historyNotice: String?
    let settings: AppSettings
    let disk: DiskMonitor
    let history: CleanHistory
    let cleanup: CleanupModel
    let reviews: [ReviewModel]

    init(
        engine: CleanupEngine = LiveCleanupEngine(),
        settings: AppSettings? = nil,
        disk: DiskMonitor? = nil,
        history: CleanHistory? = nil,
        now: @escaping () -> Date = Date.init
    ) {
        let settings = settings ?? AppSettings()
        let disk = disk ?? DiskMonitor()
        let history = history ?? CleanHistory()
        self.settings = settings
        self.disk = disk
        self.history = history
        cleanup = CleanupModel(engine: engine, settings: settings, history: history, now: now)
        reviews = ReviewCategory.allCases.map { ReviewModel(category: $0, engine: engine, history: history, now: now) }
        cleanup.onSpaceChanged = { [disk] in disk.refreshAfterCleaning() }
    }

    var activeReviews: [ReviewModel] {
        reviews.filter { settings.isIncluded($0.category.settingsID) }
    }

    func review(_ category: ReviewCategory) -> ReviewModel? {
        reviews.first { $0.category == category }
    }

    var isBusy: Bool {
        cleanup.isCleaning || reviews.contains(where: \.isTrashing)
    }

    var blocksDismiss: Bool {
        isBusy || cleanup.isConfirming || cleanup.accessPrompt != nil || showPrimer
    }

    var reclaimableBytes: UInt64 {
        cleanup.totalBytes + activeReviews.reduce(0) { $0 + $1.totalBytes }
    }

    var reviewBytes: UInt64 {
        activeReviews.reduce(0) { $0 + $1.totalBytes }
    }

    func start() {
        disk.start()
        rescanEverything()
    }

    func panelOpened() {
        showPrimer = !settings.hasSeenPrimer
        Task { await disk.refresh() }
        guard settings.rescanOnOpen else { return }
        cleanup.refreshIfStale(maxAge: Self.freshness)
        for review in activeReviews where !review.isScanning && review.isStale(maxAge: Self.freshness) {
            review.scan()
        }
    }

    func panelClosed() {
        screen = .main
        historyNotice = nil
        reviews.forEach { $0.dismissMessage() }
        cleanup.isConfirming = false
        if !cleanup.isCleaning {
            cleanup.outcome = nil
        }
    }

    func rescanEverything() {
        cleanup.scan()
        for review in reviews {
            if settings.isIncluded(review.category.settingsID) {
                review.scan()
            } else {
                review.clear()
            }
        }
        Task { await disk.refresh() }
    }

    func putBack(_ entry: HistoryEntry) async {
        let restored = await cleanup.engine.putBack(entry.trashed)
        let gone = entry.trashed.filter { !FileManager.default.fileExists(atPath: $0.trashed.path) }
        let handled = Set(restored + gone)
        history.removeTrashed(handled)
        cleanup.forgetTrashed(handled)
        reviews.forEach { $0.forgetTrashed(handled) }
        let missed = entry.trashed.count - restored.count
        historyNotice = switch (restored.count, missed) {
        case (_, 0): nil
        case (0, _): "These items are no longer in the Trash, so they could not be put back."
        default: "Put back \(restored.count) of \(entry.trashed.count). The rest are no longer in the Trash."
        }
        rescanEverything()
    }

    func applyScanningChanges() {
        cleanup.markStale()
        cleanup.refreshIfStale(maxAge: Self.freshness)
        for review in reviews {
            if !settings.isIncluded(review.category.settingsID) {
                review.clear()
            } else if review.lastScan == nil, !review.isScanning {
                review.scan()
            }
        }
    }

    func finishPrimer() {
        settings.hasSeenPrimer = true
        showPrimer = false
    }
}
