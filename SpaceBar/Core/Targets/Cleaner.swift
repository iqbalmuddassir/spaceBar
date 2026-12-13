import Foundation
import os

enum CleanProblem: Equatable {
    case needsFullDiskAccess
    case needsAutomation
    case changedSinceScan
    case inUse
    case toolFailed

    var message: String {
        switch self {
        case .needsFullDiskAccess: "macOS blocked this. Give SpaceBar Full Disk Access, then try again."
        case .needsAutomation: "SpaceBar needs permission to ask Finder to empty the Trash."
        case .changedSinceScan: "This folder changed since the last scan. Rescan, then try again."
        case .inUse: "Some files are in use. Quit the app that uses them, then try again."
        case .toolFailed: "The command did not finish. Make sure the tool is running, then try again."
        }
    }
}

struct TrashedItem: Codable, Hashable {
    let original: URL
    let trashed: URL
    let bytes: UInt64
}

struct CleanReport: Equatable {
    var freedBytes: UInt64 = 0
    var trashed: [TrashedItem] = []
    var failedCount = 0
    var problem: CleanProblem?

    var trashedBytes: UInt64 {
        trashed.reduce(0) { $0 + $1.bytes }
    }
}

struct Cleaner {
    let home: URL
    let temporaryDirectory: URL
    let measurer: Measurer
    private static let log = Logger(subsystem: "com.spacebar.app", category: "cleaner")

    func clean(_ target: Target, knownBytes: UInt64) -> CleanReport {
        var report = switch target.payload {
        case let .paths(roots): clean(roots, tier: target.tier)
        case let .command(action): run(action)
        }
        if target.tier != .trash, report.problem != .changedSinceScan {
            let remaining = measurer.measure(target).bytes
            report.freedBytes = knownBytes > remaining ? knownBytes - remaining : 0
        }
        return report
    }

    private func clean(_ roots: [GuardedPath], tier: DeleteTier) -> CleanReport {
        var items: [(url: URL, root: GuardedPath)] = []
        var unreadable = 0
        for root in roots {
            do {
                try DeleteGuard.validate(root, home: home, temporaryDirectory: temporaryDirectory)
            } catch {
                return CleanReport(problem: .changedSinceScan)
            }
            guard root.identity.kind == .directory else {
                items.append((root.url, root))
                continue
            }
            do {
                let children = try FileManager.default.contentsOfDirectory(
                    at: root.url,
                    includingPropertiesForKeys: nil
                )
                items += children.map { ($0, root) }
            } catch {
                unreadable += 1
            }
        }

        var report = tier == .trash ? moveToTrash(items) : delete(items)
        report.failedCount += unreadable
        let nothingWorked = report.failedCount > 0 && report.failedCount == items.count + unreadable
        if nothingWorked {
            report.problem = SystemCommands.hasFullDiskAccess(home: home) ? .inUse : .needsFullDiskAccess
        } else if report.failedCount > 0 {
            report.problem = .inUse
        }
        return report
    }

    private func delete(_ items: [(url: URL, root: GuardedPath)]) -> CleanReport {
        var removed = [Bool](repeating: false, count: items.count)
        removed.withUnsafeMutableBufferPointer { buffer in
            DispatchQueue.concurrentPerform(iterations: items.count) { index in
                let item = items[index]
                buffer[index] = (try? DeleteGuard.validate(item.url, inside: item.root)) != nil
                    && Self.remove(item.url)
            }
        }
        return CleanReport(failedCount: removed.filter { !$0 }.count)
    }

    private func moveToTrash(_ items: [(url: URL, root: GuardedPath)]) -> CleanReport {
        var report = CleanReport()
        for item in items {
            do {
                try DeleteGuard.validate(item.url, inside: item.root)
                let bytes = DirectorySizer.size(of: item.url)
                var resulting: NSURL?
                try FileManager.default.trashItem(at: item.url, resultingItemURL: &resulting)
                if let trashed = resulting as URL? {
                    report.trashed.append(TrashedItem(original: item.url, trashed: trashed, bytes: bytes))
                }
            } catch {
                Self.log.error("Could not move \(item.url.lastPathComponent, privacy: .public) to Trash: \(error)")
                report.failedCount += 1
            }
        }
        return report
    }

    static func remove(_ url: URL) -> Bool {
        let fileManager = FileManager.default
        if (try? fileManager.removeItem(at: url)) != nil {
            return true
        }
        makeDirectoriesWritable(under: url)
        return (try? fileManager.removeItem(at: url)) != nil || FileIdentity(url) == nil
    }

    private static func makeDirectoriesWritable(under url: URL) {
        guard FileIdentity(url)?.kind == .directory else { return }
        var directories = [url]
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey]) {
            for case let child as URL in enumerator where FileIdentity(child)?.kind == .directory {
                directories.append(child)
            }
        }
        for directory in directories {
            chmod(directory.path, 0o700)
        }
    }

    private func run(_ action: CommandAction) -> CleanReport {
        switch action {
        case .emptyTrash:
            return emptyTrash()
        case .unavailableSimulators:
            return command("/usr/bin/xcrun", ["simctl", "delete", "unavailable"])
        case .unusedSimulatorRuntimes:
            let results = SystemCommands.unusedSimulatorRuntimes().map {
                Subprocess.run("/usr/bin/xcrun", ["simctl", "runtime", "delete", $0.id], timeout: 300)
            }
            let failed = results.filter { !$0.succeeded }.count
            return CleanReport(failedCount: failed, problem: failed > 0 ? .toolFailed : nil)
        case .dockerBuildCache:
            return docker(["builder", "prune", "-f"])
        case .dockerImagesAndContainers:
            return docker(["system", "prune", "-a", "-f"])
        case .dockerVolumes:
            return docker(["volume", "prune", "-a", "-f"])
        case .timeMachineSnapshots:
            return command("/usr/bin/tmutil", ["thinlocalsnapshots", "/", "999999999999", "4"])
        }
    }

    private func docker(_ arguments: [String]) -> CleanReport {
        guard let docker = measurer.docker else { return CleanReport(failedCount: 1, problem: .toolFailed) }
        return command(docker.path, arguments)
    }

    private func command(_ executable: String, _ arguments: [String]) -> CleanReport {
        let output = Subprocess.run(executable, arguments, timeout: 600)
        guard output.succeeded else {
            Self.log.error("\(executable, privacy: .public) failed: \(output.stderr, privacy: .public)")
            return CleanReport(failedCount: 1, problem: .toolFailed)
        }
        return CleanReport()
    }

    private func emptyTrash() -> CleanReport {
        switch SystemCommands.emptyTrashWithFinder() {
        case .done:
            return CleanReport()
        case .notAllowed, .failed:
            guard let trash = GuardedPath(SystemCommands.trashURL) else {
                return CleanReport(failedCount: 1, problem: .needsAutomation)
            }
            let report = clean([trash], tier: .rebuilds)
            guard report.problem == .needsFullDiskAccess else { return report }
            return CleanReport(failedCount: 1, problem: .needsAutomation)
        }
    }
}
