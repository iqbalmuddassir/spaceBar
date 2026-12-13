import Foundation
import XCTest
@testable import SpaceBar

final class TemporaryHome {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SpaceBarTests-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    var temporaryDirectory: URL {
        url.appendingPathComponent("tmp", isDirectory: true)
    }

    @discardableResult
    func directory(_ relativePath: String) throws -> URL {
        let directory = url.appendingPathComponent(relativePath, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @discardableResult
    func file(_ relativePath: String, bytes: Int = 4096) throws -> URL {
        let file = url.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: file)
        return file
    }

    func context() throws -> DiscoveryContext {
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        return DiscoveryContext(home: url, temporaryDirectory: temporaryDirectory, environment: [:])
    }
}

extension Target {
    static func fixture(
        _ id: String,
        tier: DeleteTier = .rebuilds,
        autoSelect: Bool = true,
        owners: [String] = [],
        payload: TargetPayload = .paths([])
    ) -> Target {
        TargetDefinition(
            id: id,
            name: id.capitalized,
            note: "Note for \(id)",
            category: .general,
            tier: tier,
            autoSelect: autoSelect,
            owners: owners,
            source: .command(.emptyTrash)
        ).resolved(with: payload)
    }
}

final class FakeEngine: CleanupEngine, @unchecked Sendable {
    private let lock = NSLock()
    private var _targets: [Target]
    private var _sizes: [String: TargetSize]
    private var _reports: [String: CleanReport] = [:]
    private var _cleaned: [String] = []
    private var _measured: [String] = []
    private var _discoverCount = 0
    var runningOwner: String?
    var reviewFiles: [ReviewableFile] = []

    var discoverCount: Int {
        lock.withLock { _discoverCount }
    }

    func setTargets(_ targets: [Target]) {
        lock.withLock { _targets = targets }
    }

    init(targets: [Target], sizes: [String: TargetSize]) {
        _targets = targets
        _sizes = sizes
    }

    var cleaned: [String] {
        lock.withLock { _cleaned }
    }

    var measured: [String] {
        lock.withLock { _measured }
    }

    func setSize(_ size: TargetSize, for id: String) {
        lock.withLock { _sizes[id] = size }
    }

    func setReport(_ report: CleanReport, for id: String) {
        lock.withLock { _reports[id] = report }
    }

    func discover() async -> [Target] {
        lock.withLock {
            _discoverCount += 1
            return _targets
        }
    }

    func measure(_ target: Target) async -> TargetSize {
        lock.withLock {
            _measured.append(target.id)
            return _sizes[target.id] ?? TargetSize()
        }
    }

    func clean(_ target: Target, knownBytes: UInt64) async -> CleanReport {
        lock.withLock {
            _cleaned.append(target.id)
            let report = _reports[target.id] ?? CleanReport(freedBytes: knownBytes)
            if report.problem == nil {
                _sizes[target.id] = TargetSize()
            }
            return report
        }
    }

    func scan(_ category: ReviewCategory) async -> [ReviewableFile] {
        reviewFiles
    }

    func moveToTrash(_ files: [ReviewableFile]) async -> [TrashedItem] {
        []
    }

    func putBack(_ items: [TrashedItem]) async -> [TrashedItem] {
        items
    }

    func runningOwnerName(for target: Target) -> String? {
        target.ownerBundleIDs.isEmpty ? nil : runningOwner
    }
}

final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_800_000_000)

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}
