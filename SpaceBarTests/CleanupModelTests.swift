import Foundation
import XCTest
@testable import SpaceBar

@MainActor
final class CleanupModelTests: XCTestCase {
    private let clock = Clock()
    private var settings: AppSettings!
    private var history: CleanHistory!

    override func setUp() async throws {
        settings = AppSettings.inMemory()
        history = CleanHistory(fileURL: nil)
    }

    private func makeModel(_ engine: FakeEngine) -> CleanupModel {
        CleanupModel(engine: engine, settings: settings, history: history, now: { [clock] in clock.now })
    }

    private func size(_ bytes: UInt64, daysAgo: Double?) -> TargetSize {
        TargetSize(bytes: bytes, lastTouched: daysAgo.map { clock.now.addingTimeInterval(-$0 * RelativeAge.day) })
    }

    private func scanned(_ engine: FakeEngine) async -> CleanupModel {
        let model = makeModel(engine)
        model.scan()
        await model.waitForScan()
        return model
    }

    func testOnlyOldCachesAreTickedByDefault() async {
        let engine = FakeEngine(
            targets: [
                .fixture("old"), .fixture("fresh"), .fixture("unknown"), .fixture("careful", autoSelect: false),
                .fixture("archives", tier: .trash), .fixture("trash", tier: .permanent)
            ],
            sizes: [
                "old": size(100, daysAgo: 60), "fresh": size(100, daysAgo: 0.1), "unknown": size(100, daysAgo: nil),
                "careful": size(100, daysAgo: 60), "archives": size(100, daysAgo: 60), "trash": size(100, daysAgo: 60)
            ]
        )
        let model = await scanned(engine)

        XCTAssertEqual(model.selection.map(\.id), ["old"])
        XCTAssertNotNil(model.heldBackSummary)
    }

    func testSelectAllNeverIncludesPermanentItems() async {
        let engine = FakeEngine(
            targets: [.fixture("cache"), .fixture("archives", tier: .trash), .fixture("trash", tier: .permanent)],
            sizes: ["cache": size(1, daysAgo: 0), "archives": size(1, daysAgo: 0), "trash": size(1, daysAgo: 0)]
        )
        let model = await scanned(engine)

        model.setAllSelected(true)

        XCTAssertEqual(Set(model.selection.map(\.id)), ["cache", "archives"])
        XCTAssertTrue(model.allSelectableSelected)
    }

    func testEmptyTargetsAreHiddenAndRowsSortByTierThenSize() async {
        let engine = FakeEngine(
            targets: [.fixture("small"), .fixture("big"), .fixture("empty"), .fixture("trash", tier: .permanent)],
            sizes: ["small": size(10, daysAgo: 1), "big": size(900, daysAgo: 1), "trash": size(5000, daysAgo: 1)]
        )
        let model = await scanned(engine)

        XCTAssertEqual(model.rows.map(\.id), ["big", "small", "trash"])
    }

    func testCleaningSkipsUnacknowledgedPermanentItems() async throws {
        let engine = FakeEngine(
            targets: [.fixture("cache"), .fixture("trash", tier: .permanent)],
            sizes: ["cache": size(500, daysAgo: 90), "trash": size(800, daysAgo: 90)]
        )
        let model = await scanned(engine)
        try model.toggle(XCTUnwrap(model.rows.first { $0.id == "trash" }))

        await model.clean(includingPermanent: false)

        XCTAssertEqual(engine.cleaned, ["cache"])
        XCTAssertEqual(model.outcome?.freedBytes, 500)
        XCTAssertEqual(history.entries.first?.freedBytes, 500)
        XCTAssertEqual(model.activity, .idle)
    }

    func testFailuresStayTickedAndRaiseThePermissionPrompt() async {
        let engine = FakeEngine(
            targets: [.fixture("ok"), .fixture("locked")],
            sizes: ["ok": size(100, daysAgo: 90), "locked": size(200, daysAgo: 90)]
        )
        engine.setReport(CleanReport(failedCount: 3, problem: .needsFullDiskAccess), for: "locked")
        let model = await scanned(engine)

        await model.clean(includingPermanent: false)

        XCTAssertEqual(model.outcome?.failures.map(\.targetID), ["locked"])
        XCTAssertEqual(model.accessPrompt, .fullDiskAccess)
        XCTAssertEqual(model.selection.map(\.id), ["locked"])
        XCTAssertEqual(model.rows.map(\.id), ["locked"])
    }

    func testRetryCleansOnlyFailures() async {
        let engine = FakeEngine(
            targets: [.fixture("ok"), .fixture("locked")],
            sizes: ["ok": size(100, daysAgo: 90), "locked": size(200, daysAgo: 90)]
        )
        engine.setReport(CleanReport(failedCount: 1, problem: .inUse), for: "locked")
        let model = await scanned(engine)
        await model.clean(includingPermanent: false)
        engine.setReport(CleanReport(freedBytes: 200), for: "locked")

        await model.retryFailures()

        XCTAssertEqual(engine.cleaned.filter { $0 == "ok" }.count, 1)
        XCTAssertEqual(engine.cleaned.last, "locked")
        XCTAssertEqual(engine.cleaned.count, 3)
        XCTAssertEqual(model.outcome?.failures, [])
    }

    func testEmptyTrashRunsBeforeItemsAreMovedToTheTrash() {
        let rows = [
            CleanupRow(target: .fixture("archives", tier: .trash), measurement: TargetSize(bytes: 1)),
            CleanupRow(
                target: .fixture("empty-trash", tier: .permanent, payload: .command(.emptyTrash)),
                measurement: TargetSize(bytes: 1)
            ),
            CleanupRow(target: .fixture("cache"), measurement: TargetSize(bytes: 1))
        ]

        XCTAssertEqual(CleanupModel.ordered(rows).map(\.id), ["empty-trash", "archives", "cache"])
    }

    func testRetryAfterAFolderChangedUsesAFreshScanOfIt() async {
        let engine = FakeEngine(targets: [.fixture("cache")], sizes: ["cache": size(100, daysAgo: 90)])
        engine.setReport(CleanReport(failedCount: 1, problem: .changedSinceScan), for: "cache")
        let model = await scanned(engine)
        await model.clean(includingPermanent: false)
        let discoveries = engine.discoverCount
        engine.setReport(CleanReport(freedBytes: 100), for: "cache")

        await model.retryFailures()

        XCTAssertEqual(engine.discoverCount, discoveries + 1)
        XCTAssertEqual(model.outcome?.failures, [])
    }

    func testPutBackFromHistoryUpdatesTheResultScreen() async throws {
        let item = TrashedItem(original: URL(fileURLWithPath: "/a"), trashed: URL(fileURLWithPath: "/b"), bytes: 10)
        let engine = FakeEngine(
            targets: [.fixture("archives", tier: .trash)],
            sizes: ["archives": size(10, daysAgo: 90)]
        )
        engine.setReport(CleanReport(trashed: [item]), for: "archives")
        let app = AppModel(
            engine: engine,
            settings: settings,
            disk: DiskMonitor(read: { nil }),
            history: history,
            now: { [clock] in clock.now }
        )
        app.cleanup.scan()
        await app.cleanup.waitForScan()
        try app.cleanup.toggle(XCTUnwrap(app.cleanup.rows.first))
        await app.cleanup.clean(includingPermanent: false)
        XCTAssertEqual(app.cleanup.outcome?.trashed, [item])

        try await app.putBack(XCTUnwrap(history.entries.first))

        XCTAssertEqual(app.cleanup.outcome?.trashed, [])
        XCTAssertEqual(history.entries.first?.trashed, [])
    }

    func testOpeningThePanelReusesFreshResults() async {
        let engine = FakeEngine(targets: [.fixture("cache")], sizes: ["cache": size(1, daysAgo: 1)])
        let model = await scanned(engine)
        XCTAssertEqual(engine.measured.count, 1)

        clock.advance(30)
        model.refreshIfStale(maxAge: 60)
        await model.waitForScan()
        XCTAssertEqual(engine.measured.count, 1)

        clock.advance(60)
        model.refreshIfStale(maxAge: 60)
        await model.waitForScan()
        XCTAssertEqual(engine.measured.count, 2)
    }

    func testExcludedTargetsAreNotMeasured() async {
        settings.setIncluded(false, "skipped")
        let engine = FakeEngine(
            targets: [.fixture("kept"), .fixture("skipped")],
            sizes: ["kept": size(1, daysAgo: 1), "skipped": size(1, daysAgo: 1)]
        )
        _ = await scanned(engine)

        XCTAssertEqual(engine.measured, ["kept"])
    }

    func testOwnerAppIsReportedWhenRunning() async {
        let engine = FakeEngine(
            targets: [.fixture("derived", owners: ["com.apple.dt.Xcode"])],
            sizes: ["derived": size(1, daysAgo: 90)]
        )
        engine.runningOwner = "Xcode"
        let model = await scanned(engine)

        XCTAssertEqual(model.ownerAppName(for: model.rows[0]), "Xcode")
    }
}

@MainActor
final class StateTests: XCTestCase {
    func testHistoryPersistsAndCaps() throws {
        let home = try TemporaryHome()
        let file = home.url.appendingPathComponent("history.json")
        let history = CleanHistory(fileURL: file)
        for index in 0 ..< CleanHistory.limit + 5 {
            history.record(HistoryEntry(
                date: Date(timeIntervalSince1970: Double(index)),
                freedBytes: 10,
                names: ["x"],
                trashed: []
            ))
        }
        history.record(HistoryEntry(date: .now, freedBytes: 0, names: ["nothing"], trashed: []))

        let reloaded = CleanHistory(fileURL: file)
        XCTAssertEqual(reloaded.entries.count, CleanHistory.limit)
        XCTAssertEqual(reloaded.totalBytes, UInt64(CleanHistory.limit) * 10)
    }

    func testStaleDaysStaysInRange() {
        let settings = AppSettings.inMemory()
        settings.staleDays = 0
        XCTAssertEqual(settings.staleDays, AppSettings.staleDayRange.lowerBound)
        settings.staleDays = 5000
        XCTAssertEqual(settings.staleDays, AppSettings.staleDayRange.upperBound)
    }

    func testReviewScanDropsFilesThatAreGoneByTheTimeItFinishes() async throws {
        let home = try TemporaryHome()
        let kept = try home.file("Desktop/Screenshot 1.png")
        let moved = try home.file("Desktop/Screenshot 2.png")
        let engine = FakeEngine(targets: [], sizes: [:])
        engine.reviewFiles = [kept, moved].map {
            ReviewableFile(url: $0, kind: .screenshot, byteSize: 4096, modified: .now)
        }
        try FileManager.default.removeItem(at: moved)
        let review = ReviewModel(
            category: .screenshotsAndRecordings,
            engine: engine,
            history: CleanHistory(fileURL: nil)
        )

        review.scan()
        await review.waitForScan()

        XCTAssertEqual(review.files.map(\.url), [kept])
    }

    func testTrashMessagesSayWhatHappened() {
        XCTAssertEqual(ReviewModel.trashMessage(moved: 1, failed: 0), "Moved 1 item to the Trash.")
        XCTAssertTrue(ReviewModel.trashMessage(moved: 0, failed: 2).hasPrefix("Nothing was moved."))
        XCTAssertEqual(
            ReviewModel.trashMessage(moved: 2, failed: 1),
            "Moved 2 items to the Trash. 1 item changed since the scan and stayed where they were."
        )
    }

    func testCriticalStaysBelowWarning() {
        let settings = AppSettings.inMemory()
        settings.setWarningFraction(0.10)
        settings.setCriticalFraction(0.30)
        XCTAssertLessThan(settings.criticalFraction, settings.warningFraction)
    }

    func testPillOnlyChangesWhenItLooksDifferent() {
        let settings = AppSettings.inMemory()
        let first = Pill(
            snapshot: DiskSnapshot(freeBytes: 320_000_000_000, totalBytes: 512_000_000_000),
            settings: settings
        )
        let tiny = Pill(
            snapshot: DiskSnapshot(freeBytes: 320_000_004_096, totalBytes: 512_000_000_000),
            settings: settings
        )
        XCTAssertEqual(first, tiny)

        settings.showPercentageInPill = true
        let percent = Pill(
            snapshot: DiskSnapshot(freeBytes: 320_000_000_000, totalBytes: 512_000_000_000),
            settings: settings
        )
        XCTAssertNotEqual(first, percent)
        XCTAssertEqual(percent.text, "63%")
    }

    func testFullColorOnlyWhenCriticalKeepsCriticalSolid() {
        let settings = AppSettings.inMemory()
        settings.fullColorOnlyWhenCritical = true
        let healthy = Pill(snapshot: DiskSnapshot(freeBytes: 300, totalBytes: 1000), settings: settings)
        let critical = Pill(snapshot: DiskSnapshot(freeBytes: 50, totalBytes: 1000), settings: settings)
        XCTAssertFalse(healthy.isSolid)
        XCTAssertTrue(critical.isSolid)
    }
}
