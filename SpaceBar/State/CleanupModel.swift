import Foundation
import Observation

enum AccessPrompt: Equatable {
    case fullDiskAccess
    case automation
}

struct CleanupRow: Identifiable, Equatable {
    let target: Target
    var measurement: TargetSize
    var problem: CleanProblem?

    var id: String {
        target.id
    }

    var recency: Recency? {
        measurement.lastTouched.map { Recency(activity: target.activity, lastTouched: $0) }
    }

    var sizeLabel: String {
        if measurement.bytes == 0, let count = measurement.itemCount, count > 0 {
            return count == 1 ? "1 item" : "\(count) items"
        }
        return ByteFormatting.string(from: measurement.bytes)
    }
}

struct CleanOutcome: Equatable {
    struct Failure: Equatable, Identifiable {
        let targetID: String
        let name: String
        let problem: CleanProblem

        var message: String {
            problem.message
        }

        var id: String {
            targetID
        }
    }

    let date: Date
    var attempted = 0
    var freedBytes: UInt64 = 0
    var trashed: [TrashedItem] = []
    var names: [String] = []
    var failures: [Failure] = []
    var putBackFailed = false

    var trashedBytes: UInt64 {
        trashed.reduce(0) { $0 + $1.bytes }
    }

    var cleanedCount: Int {
        attempted - failures.count
    }

    var historyEntry: HistoryEntry {
        HistoryEntry(date: date, freedBytes: freedBytes, names: names, trashed: trashed)
    }
}

@MainActor
@Observable
final class CleanupModel {
    enum Activity: Equatable {
        case idle
        case scanning(done: Int, total: Int)
        case cleaning(done: Int, total: Int, name: String)
    }

    static let maxConcurrentMeasurements = 6

    private(set) var rows: [CleanupRow] = []
    private(set) var activity: Activity = .idle
    private(set) var lastScan: Date?
    var outcome: CleanOutcome?
    var accessPrompt: AccessPrompt?
    var isConfirming = false
    private(set) var overrides: [String: Bool] = [:]

    @ObservationIgnored let engine: CleanupEngine
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let history: CleanHistory
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored var onSpaceChanged: () -> Void = { }

    init(engine: CleanupEngine, settings: AppSettings, history: CleanHistory, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.settings = settings
        self.history = history
        self.now = now
    }

    var visibleRows: [CleanupRow] {
        rows.filter { settings.isIncluded($0.id) }
    }

    func rows(in tier: DeleteTier) -> [CleanupRow] {
        visibleRows.filter { $0.target.tier == tier }
    }

    var isScanning: Bool {
        if case .scanning = activity {
            return true
        }
        return false
    }

    var isCleaning: Bool {
        if case .cleaning = activity {
            return true
        }
        return false
    }

    var totalBytes: UInt64 {
        visibleRows.reduce(0) { $0 + $1.measurement.bytes }
    }

    func bytes(in tier: DeleteTier) -> UInt64 {
        rows(in: tier).reduce(0) { $0 + $1.measurement.bytes }
    }

    func isStale(maxAge: TimeInterval) -> Bool {
        guard let lastScan else { return true }
        return now().timeIntervalSince(lastScan) > maxAge
    }

    func markStale() {
        lastScan = nil
    }

    func refreshIfStale(maxAge: TimeInterval = 60) {
        guard activity == .idle, isStale(maxAge: maxAge) else { return }
        scan()
    }

    func scan() {
        guard !isCleaning else { return }
        scanTask?.cancel()
        scanTask = Task { await runScan() }
    }

    func waitForScan() async {
        await scanTask?.value
    }

    private func runScan() async {
        activity = .scanning(done: 0, total: 0)
        let targets = await engine.discover().filter { settings.isIncluded($0.id) }
        guard !Task.isCancelled else { return }
        activity = .scanning(done: 0, total: targets.count)
        let measured = await measure(targets) { [weak self] done in
            guard !Task.isCancelled else { return }
            self?.activity = .scanning(done: done, total: targets.count)
        }
        guard !Task.isCancelled else { return }
        rows = Self.sorted(measured.filter(\.measurement.hasContent))
        lastScan = now()
        activity = .idle
    }

    private func measure(_ targets: [Target], progress: @escaping (Int) -> Void) async -> [CleanupRow] {
        let engine = engine
        var results: [CleanupRow] = []
        await withTaskGroup(of: CleanupRow.self) { group in
            var pending = targets.makeIterator()
            for _ in 0 ..< Self.maxConcurrentMeasurements {
                guard let target = pending.next() else { break }
                group.addTask { await CleanupRow(target: target, measurement: engine.measure(target)) }
            }
            for await row in group where !Task.isCancelled {
                results.append(row)
                progress(results.count)
                if let target = pending.next() {
                    _ = group.addTaskUnlessCancelled {
                        await CleanupRow(target: target, measurement: engine.measure(target))
                    }
                }
            }
        }
        return results
    }

    private static func sorted(_ rows: [CleanupRow]) -> [CleanupRow] {
        rows.sorted {
            ($0.target.tier, $1.measurement.bytes, $0.target.name) < (
                $1.target.tier,
                $0.measurement.bytes,
                $1.target.name
            )
        }
    }

    func isSelected(_ row: CleanupRow) -> Bool {
        overrides[row.id] ?? isSelectedByDefault(row)
    }

    func isSelectedByDefault(_ row: CleanupRow) -> Bool {
        row.target.isSelectableByDefault
            && row.recency?.temperature(staleAfter: settings.staleInterval, now: now()) == .cold
    }

    func toggle(_ row: CleanupRow) {
        overrides[row.id] = !isSelected(row)
    }

    var selection: [CleanupRow] {
        visibleRows.filter { isSelected($0) && $0.measurement.hasContent }
    }

    var selectedBytes: UInt64 {
        selection.reduce(0) { $0 + $1.measurement.bytes }
    }

    var allSelectableSelected: Bool {
        let selectable = visibleRows.filter { $0.target.tier != .permanent }
        return !selectable.isEmpty && selectable.allSatisfy(isSelected)
    }

    func setAllSelected(_ selected: Bool) {
        for row in visibleRows {
            overrides[row.id] = selected && row.target.tier != .permanent
        }
    }

    func selectRebuildable() {
        for row in rows(in: .rebuilds) {
            overrides[row.id] = true
        }
    }

    var heldBackSummary: String? {
        let held = rows(in: .rebuilds).filter { overrides[$0.id] == nil && !isSelectedByDefault($0) }
        guard let first = held.first else { return nil }
        if held.count == 1 {
            if !first.target.autoSelect {
                return "\(first.target.name) is left off. Tick it if you want it cleaned."
            }
            guard let recency = first.recency else {
                return "\(first.target.name) is left off because its age is unknown."
            }
            return "\(first.target.name) is left off. \(recency.phrase(now: now()))."
        }
        return "\(held.count) items are left off because they were used recently or need a look first."
    }

    func ownerAppName(for row: CleanupRow) -> String? {
        engine.runningOwnerName(for: row.target)
    }

    func clean(includingPermanent: Bool) async {
        isConfirming = false
        let work = Self.ordered(selection.filter { includingPermanent || $0.target.tier != .permanent })
        guard !work.isEmpty, !isCleaning else { return }
        scanTask?.cancel()
        var result = CleanOutcome(date: now())
        for (index, row) in work.enumerated() {
            activity = .cleaning(done: index, total: work.count, name: row.target.name)
            let report = await engine.clean(row.target, knownBytes: row.measurement.bytes)
            record(report, for: row, into: &result)
        }
        finishCleaning(work, outcome: result)
        await remeasure(work.map(\.target))
    }

    static func ordered(_ work: [CleanupRow]) -> [CleanupRow] {
        let emptiesTrash = { (row: CleanupRow) in row.target.payload == .command(.emptyTrash) }
        return work.filter(emptiesTrash) + work.filter { !emptiesTrash($0) }
    }

    func retryFailures() async {
        guard let failures = outcome?.failures, !failures.isEmpty else { return }
        let ids = Set(failures.map(\.targetID))
        if failures.contains(where: { $0.problem == .changedSinceScan }) {
            let fresh = await Dictionary(uniqueKeysWithValues: engine.discover().map { ($0.id, $0) })
            rows = rows.compactMap { row in
                guard ids.contains(row.id) else { return row }
                guard let target = fresh[row.id] else { return nil }
                return CleanupRow(target: target, measurement: row.measurement, problem: row.problem)
            }
        }
        overrides = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, ids.contains($0.id)) })
        outcome = nil
        await clean(includingPermanent: true)
    }

    func putBack() async {
        guard let trashed = outcome?.trashed, !trashed.isEmpty else { return }
        let restored = await engine.putBack(trashed)
        history.removeTrashed(Set(restored))
        outcome?.trashed.removeAll(where: restored.contains)
        outcome?.putBackFailed = restored.count < trashed.count
        scan()
    }

    func forgetTrashed(_ items: Set<TrashedItem>) {
        outcome?.trashed.removeAll(where: items.contains)
    }

    private func record(_ report: CleanReport, for row: CleanupRow, into outcome: inout CleanOutcome) {
        outcome.attempted += 1
        outcome.freedBytes += report.freedBytes
        outcome.trashed += report.trashed
        if report.freedBytes > 0 || !report.trashed.isEmpty {
            outcome.names.append(row.target.name)
        }
        if let problem = report.problem {
            outcome.failures.append(.init(targetID: row.id, name: row.target.name, problem: problem))
            switch problem {
            case .needsFullDiskAccess: accessPrompt = .fullDiskAccess
            case .needsAutomation: accessPrompt = .automation
            default: break
            }
        }
        if let index = rows.firstIndex(where: { $0.id == row.id }) {
            rows[index].problem = report.problem
        }
    }

    private func finishCleaning(_ work: [CleanupRow], outcome result: CleanOutcome) {
        activity = .idle
        let failed = Set(result.failures.map(\.targetID))
        overrides = Dictionary(uniqueKeysWithValues: failed.map { ($0, true) })
        outcome = result
        history.record(result.historyEntry)
        onSpaceChanged()
    }

    private func remeasure(_ targets: [Target]) async {
        let updated = await measure(targets) { _ in }
        var byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        for row in updated {
            var merged = row
            merged.problem = byID[row.id]?.problem
            byID[row.id] = merged.measurement.hasContent ? merged : nil
        }
        rows = Self.sorted(Array(byID.values))
    }
}
