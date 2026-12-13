import Foundation
import XCTest
@testable import SpaceBar

final class TargetCatalogTests: XCTestCase {
    func testIDsAreUnique() {
        let ids = TargetCatalog.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    func testPermanentTargetsAreNeverTickedForYou() {
        for definition in TargetCatalog.all where definition.tier != .rebuilds {
            let target = definition.resolved(with: .command(.emptyTrash))
            XCTAssertFalse(target.isSelectableByDefault, definition.id)
        }
    }

    func testDockerVolumesAreTheirOwnPermanentTarget() throws {
        let volumes = try XCTUnwrap(TargetCatalog.all.first { $0.id == "docker-volumes" })
        let images = try XCTUnwrap(TargetCatalog.all.first { $0.id == "docker-images" })
        XCTAssertEqual(volumes.tier, .permanent)
        XCTAssertEqual(images.tier, .permanent)
    }

    func testDiscoveryFindsOnlyExistingPathsAndAssignsTiers() throws {
        let home = try TemporaryHome()
        try home.file("Library/Developer/Xcode/DerivedData/App/x.o")
        try home.file("Library/Developer/Xcode/Archives/2026/App.xcarchive/Info.plist")
        let definitions = TargetCatalog.all
            .filter { ["xcode-derived", "xcode-archives", "gradle-caches"].contains($0.id) }

        let targets = try TargetDiscovery.discover(definitions, in: home.context())

        XCTAssertEqual(Set(targets.map(\.id)), ["xcode-derived", "xcode-archives"])
        XCTAssertEqual(targets.first { $0.id == "xcode-archives" }?.tier, .trash)
    }

    func testCacheSweepSkipsClaimedAndSystemFolders() throws {
        let home = try TemporaryHome()
        try home.file("Library/Caches/com.apple.Safari/cache.db")
        try home.file("Library/Caches/CloudKit/x")
        try home.file("Library/Caches/Homebrew/bottle.tar.gz")
        try home.file("Library/Caches/com.example.editor/blob")
        let definitions = TargetCatalog.all.filter { ["app-caches", "homebrew"].contains($0.id) }

        let targets = try TargetDiscovery.discover(definitions, in: home.context())
        let sweep = try XCTUnwrap(targets.first { $0.id == "app-caches" })

        XCTAssertEqual(sweep.paths.map(\.url.lastPathComponent), ["com.example.editor"])
        XCTAssertEqual(targets.first { $0.id == "homebrew" }?.paths.first?.url.lastPathComponent, "Homebrew")
    }

    func testEnvironmentOverrideMustNameTheTool() throws {
        let home = try TemporaryHome()
        let documents = try home.directory("Documents")
        let uv = try home.directory("custom/uv")
        let fallback = home.url.appendingPathComponent(".cache/uv")

        let hostile = DiscoveryContext(
            home: home.url,
            temporaryDirectory: home.temporaryDirectory,
            environment: ["UV_CACHE_DIR": documents.path]
        )
        let honest = DiscoveryContext(
            home: home.url,
            temporaryDirectory: home.temporaryDirectory,
            environment: ["UV_CACHE_DIR": uv.path]
        )

        XCTAssertEqual(hostile.environmentDirectory("UV_CACHE_DIR", requiring: "uv", fallback: fallback), fallback)
        XCTAssertEqual(honest.environmentDirectory("UV_CACHE_DIR", requiring: "uv", fallback: fallback).path, uv.path)
    }

    func testToolFolderMustBeNamedExactlyNotJustContainTheName() throws {
        let home = try TemporaryHome()
        let userHome = try home.directory("yuvraj")
        let projects = try home.directory("yuvraj/Projects")
        let fallback = userHome.appendingPathComponent(".cache/uv")
        let context = DiscoveryContext(
            home: userHome,
            temporaryDirectory: home.temporaryDirectory,
            environment: ["UV_CACHE_DIR": projects.path]
        )

        XCTAssertEqual(context.environmentDirectory("UV_CACHE_DIR", requiring: "uv", fallback: fallback), fallback)
    }

    func testCacheSweepLeavesFoldersThatHoldAnotherTarget() throws {
        let home = try TemporaryHome()
        let captures = try home.directory("Library/Caches/Google/AndroidStudio2026.1/captures")
        try home.file("Library/Caches/Google/AndroidStudio2026.1/captures/trace.hprof")
        try home.file("Library/Caches/com.example.tool/blob")
        let definitions = [
            TargetDefinition(id: "sweep", name: "Sweep", note: "", category: .general, source: .cacheSweep),
            TargetDefinition(
                id: "captures",
                name: "Captures",
                note: "",
                category: .android,
                tier: .trash,
                source: .paths { _ in [captures] }
            )
        ]

        let targets = try TargetDiscovery.discover(definitions, in: home.context())

        let sweep = try XCTUnwrap(targets.first { $0.id == "sweep" })
        XCTAssertEqual(sweep.paths.map(\.url.lastPathComponent), ["com.example.tool"])
    }
}

final class SystemParsingTests: XCTestCase {
    func testDockerUsageSplitsBuildCacheImagesAndVolumes() {
        let output = """
        Images\t3.2GB (61%)
        Containers\t12.5MB (100%)
        Local Volumes\t1.1GB (80%)
        Build Cache\t845.3MB
        """
        let usage = DockerUsage.parse(output)
        XCTAssertEqual(usage.buildCache, 845_300_000)
        XCTAssertEqual(usage.imagesAndContainers, 3_212_500_000)
        XCTAssertEqual(usage.volumes, 1_100_000_000)
    }

    func testDockerSizeUnits() {
        XCTAssertEqual(DockerUsage.parseSize("0B"), 0)
        XCTAssertEqual(DockerUsage.parseSize("1.5kB"), 1500)
        XCTAssertEqual(DockerUsage.parseSize("2TB"), 2_000_000_000_000)
        XCTAssertEqual(DockerUsage.parseSize("garbage"), 0)
    }

    func testScreenshotClassification() {
        XCTAssertEqual(ReviewScanner.classify(URL(fileURLWithPath: "/a/Screenshot 2026-01-01.png")), .screenshot)
        XCTAssertEqual(ReviewScanner.classify(URL(fileURLWithPath: "/a/Screen Recording 1.mov")), .recording)
        XCTAssertEqual(ReviewScanner.classify(URL(fileURLWithPath: "/a/Tool.dmg")), .installer)
        XCTAssertNil(ReviewScanner.classify(URL(fileURLWithPath: "/a/holiday.png")))
    }

    func testSubprocessCapturesOutput() {
        let output = Subprocess.run("/bin/echo", ["hello"])
        XCTAssertTrue(output.succeeded)
        XCTAssertEqual(output.stdout, "hello")
    }

    func testSubprocessTimesOut() {
        let started = Date()
        let output = Subprocess.run("/bin/sleep", ["5"], timeout: 0.3)
        XCTAssertTrue(output.timedOut)
        XCTAssertFalse(output.succeeded)
        XCTAssertLessThan(Date().timeIntervalSince(started), 4)
    }

    func testSubprocessKillsAToolThatIgnoresTerminate() {
        let started = Date()
        let output = Subprocess.run("/bin/sh", ["-c", "trap '' TERM; sleep 20"], timeout: 0.3)
        XCTAssertTrue(output.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 6)
    }

    func testSubprocessReportsMissingExecutable() {
        XCTAssertEqual(Subprocess.run("/nonexistent/tool"), .notLaunched)
    }

    func testUntrustedExecutablesAreRejected() throws {
        let home = try TemporaryHome()
        let tool = try home.file("bin/tool")
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: tool.path)
        XCTAssertFalse(ToolLocator.isTrustedExecutable(tool))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        XCTAssertTrue(ToolLocator.isTrustedExecutable(tool))
    }
}
