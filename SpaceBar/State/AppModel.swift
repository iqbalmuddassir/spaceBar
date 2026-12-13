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
        history.removeTrashed(Set(restored))
        rescanEverything()
    }

    func finishPrimer() {
        settings.hasSeenPrimer = true
        showPrimer = false
    }
}
