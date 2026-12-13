import Foundation
import XCTest
@testable import SpaceBar

final class DeleteSafetyTests: XCTestCase {
    func testProtectedHomeFoldersAreNeverEligible() throws {
        let home = try TemporaryHome()
        for folder in ["Desktop", "Documents", "Library", "Library/Caches", "Library/Application Support", ".ssh"] {
            let url = home.url.appendingPathComponent(folder)
            XCTAssertFalse(
                DeleteGuard.isEligibleRoot(url, home: home.url, temporaryDirectory: home.temporaryDirectory),
                folder
            )
        }
        XCTAssertFalse(DeleteGuard.isEligibleRoot(
            home.url,
            home: home.url,
            temporaryDirectory: home.temporaryDirectory
        ))
    }

    func testPathsOutsideHomeAreNeverEligible() throws {
        let home = try TemporaryHome()
        for path in ["/", "/System", "/Applications", "/usr/local"] {
            XCTAssertFalse(
                DeleteGuard.isEligibleRoot(
                    URL(fileURLWithPath: path),
                    home: home.url,
                    temporaryDirectory: home.temporaryDirectory
                )
            )
        }
    }

    func testCacheFoldersInsideHomeAndTempAreEligible() throws {
        let home = try TemporaryHome()
        let derivedData = home.url.appendingPathComponent("Library/Developer/Xcode/DerivedData")
        XCTAssertTrue(DeleteGuard.isEligibleRoot(
            derivedData,
            home: home.url,
            temporaryDirectory: home.temporaryDirectory
        ))
        XCTAssertTrue(DeleteGuard.isEligibleRoot(
            home.temporaryDirectory,
            home: home.url,
            temporaryDirectory: home.temporaryDirectory
        ))
    }

    func testRootSwappedForSymlinkIsRefusedAndNothingIsDeleted() throws {
        let home = try TemporaryHome()
        let cache = try home.directory("Library/Caches/Tool")
        try home.file("Library/Caches/Tool/blob")
        let precious = try home.file("Documents/precious.txt")
        let target = try XCTUnwrap(TargetDiscovery.discover(
            [TargetDefinition(id: "tool", name: "Tool", note: "", category: .general, source: .paths { _ in [cache] })],
            in: home.context()
        ).first)

        try FileManager.default.removeItem(at: cache)
        try FileManager.default.createSymbolicLink(at: cache, withDestinationURL: precious.deletingLastPathComponent())

        let report = cleaner(home).clean(target, knownBytes: 4096)

        XCTAssertEqual(report.problem, .changedSinceScan)
        XCTAssertTrue(FileManager.default.fileExists(atPath: precious.path))
    }

    func testSymlinkRootsAreNeverDiscovered() throws {
        let home = try TemporaryHome()
        let real = try home.directory("Documents/real")
        let link = home.url.appendingPathComponent(".npm/_cacache")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let found = try TargetDiscovery.discover(
            [TargetDefinition(id: "npm", name: "npm", note: "", category: .javascript, source: .paths { _ in [link] })],
            in: home.context()
        )

        XCTAssertTrue(found.isEmpty)
    }

    func testRebuildCleanEmptiesContentsButKeepsTheFolder() throws {
        let home = try TemporaryHome()
        let cache = try home.directory("Library/Developer/Xcode/DerivedData")
        try home.file("Library/Developer/Xcode/DerivedData/App-abc/Build/output.o", bytes: 100_000)
        try home.file("Library/Developer/Xcode/DerivedData/info.plist")
        let target = try XCTUnwrap(TargetDiscovery.discover(
            [TargetDefinition(id: "dd", name: "DD", note: "", category: .xcode, source: .paths { _ in [cache] })],
            in: home.context()
        ).first)

        let report = cleaner(home).clean(target, knownBytes: 200_000)

        XCTAssertNil(report.problem)
        XCTAssertGreaterThan(report.freedBytes, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path), [])
    }

    func testItemIsRefusedWhenItsFolderIsReplacedAfterListing() throws {
        let home = try TemporaryHome()
        let cache = try home.directory("Library/Caches/Tool")
        let item = try home.file("Library/Caches/Tool/blob")
        let root = try XCTUnwrap(GuardedPath(cache))
        XCTAssertNoThrow(try DeleteGuard.validate(item, inside: root))

        try FileManager.default.removeItem(at: cache)
        try home.file("Library/Caches/Tool/blob")

        XCTAssertThrowsError(try DeleteGuard.validate(item, inside: root))
    }

    func testPutBackOnlyTrustsItemsInATrashFolder() {
        XCTAssertTrue(LiveCleanupEngine.isInTrash(URL(fileURLWithPath: "/Users/a/.Trash/App.xcarchive")))
        XCTAssertTrue(LiveCleanupEngine.isInTrash(URL(fileURLWithPath: "/Volumes/Disk/.Trashes/501/x")))
        XCTAssertFalse(LiveCleanupEngine.isInTrash(URL(fileURLWithPath: "/Users/a/Documents/x")))
        XCTAssertFalse(LiveCleanupEngine.isInTrash(URL(fileURLWithPath: "/Users/a/.Trash/../Documents/x")))
    }

    func testBatchSizingMatchesEachFolderMeasuredAlone() throws {
        let home = try TemporaryHome()
        let first = try home.directory("a")
        let second = try home.directory("b")
        try home.file("a/one", bytes: 200_000)
        try home.file("b/two", bytes: 300_000)
        let file = try home.file("c", bytes: 100_000)

        let together = DirectorySizer.size(of: [first, second, file])
        let apart = DirectorySizer.size(of: first) + DirectorySizer.size(of: second) + DirectorySizer.size(of: file)

        XCTAssertEqual(together, apart)
        XCTAssertGreaterThanOrEqual(together, 600_000)
    }

    func testReadOnlyTreesAreRemoved() throws {
        let home = try TemporaryHome()
        let module = try home.directory("go/pkg/mod/example.com/lib@v1")
        try home.file("go/pkg/mod/example.com/lib@v1/lib.go")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: module.path)

        XCTAssertTrue(Cleaner.remove(home.url.appendingPathComponent("go/pkg/mod/example.com")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: module.path))
    }

    func testReviewFileReplacedAfterScanIsNotTrashable() throws {
        let home = try TemporaryHome()
        let shot = try home.file("Desktop/Screenshot 2026-01-01 at 10.00.00.png")
        let file = ReviewableFile(url: shot, kind: .screenshot, byteSize: 4096, modified: .now)
        XCTAssertTrue(ReviewScanner.isStillTrashable(file, home: home.url))

        try FileManager.default.removeItem(at: shot)
        try home.file("Desktop/Screenshot 2026-01-01 at 10.00.00.png")

        XCTAssertFalse(ReviewScanner.isStillTrashable(file, home: home.url))
    }

    func testRenamedReviewFileThatNoLongerMatchesIsNotTrashable() throws {
        let home = try TemporaryHome()
        let installer = try home.file("Downloads/Tool.dmg")
        let file = ReviewableFile(url: installer, kind: .screenshot, byteSize: 4096, modified: .now)

        XCTAssertFalse(ReviewScanner.isStillTrashable(file, home: home.url))
    }

    func testScannerNeverEntersMediaLibraries() throws {
        let home = try TemporaryHome()
        try home.file("Movies/Screen Recording 1.mov")
        try home.file("Movies/TV/Screen Recording 2.mov")
        try home.file("Pictures/Photos Library.photoslibrary/Screenshot 1.png")

        let found = ReviewScanner.scan(.screenshotsAndRecordings, home: home.url)
            .filter { $0.url.path.hasPrefix(home.url.path) }

        XCTAssertEqual(found.map(\.url.lastPathComponent), ["Screen Recording 1.mov"])
        XCTAssertTrue(MediaLibrary.isProtected(home.url.appendingPathComponent("Music/Music")))
        XCTAssertFalse(MediaLibrary.isProtected(home.url.appendingPathComponent("Movies/Clips")))
    }

    private func cleaner(_ home: TemporaryHome) -> Cleaner {
        Cleaner(
            home: home.url,
            temporaryDirectory: home.temporaryDirectory,
            measurer: Measurer(home: home.url, docker: nil)
        )
    }
}
