import AppKit
import Foundation

protocol CleanupEngine {
    func discover() async -> [Target]
    func measure(_ target: Target) async -> TargetSize
    func clean(_ target: Target, knownBytes: UInt64) async -> CleanReport
    func scan(_ category: ReviewCategory) async -> [ReviewableFile]
    func moveToTrash(_ files: [ReviewableFile]) async -> [TrashedItem]
    func putBack(_ items: [TrashedItem]) async -> [TrashedItem]
    func runningOwnerName(for target: Target) -> String?
}

final class LiveCleanupEngine: CleanupEngine, @unchecked Sendable {
    let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
    let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).standardizedFileURL
    private let docker: URL?
    private let dockerCache = DockerUsageCache()

    init() {
        docker = ToolLocator(home: home).url(for: "docker")
    }

    private var measurer: Measurer {
        let docker = docker
        let cache = dockerCache
        return Measurer(home: home, docker: docker) {
            cache.value { docker.map(SystemCommands.dockerUsage(docker:)) ?? DockerUsage() }
        }
    }

    func discover() async -> [Target] {
        let context = DiscoveryContext(home: home, temporaryDirectory: temporaryDirectory)
        return await BackgroundWork.run { TargetDiscovery.discover(in: context) }
    }

    func measure(_ target: Target) async -> TargetSize {
        let measurer = measurer
        return await BackgroundWork.run { measurer.measure(target) }
    }

    func clean(_ target: Target, knownBytes: UInt64) async -> CleanReport {
        dockerCache.invalidate()
        let cleaner = Cleaner(home: home, temporaryDirectory: temporaryDirectory, measurer: measurer)
        return await BackgroundWork.run(qos: .userInitiated) { cleaner.clean(target, knownBytes: knownBytes) }
    }

    func scan(_ category: ReviewCategory) async -> [ReviewableFile] {
        let home = home
        return await BackgroundWork.run { ReviewScanner.scan(category, home: home) }
    }

    func moveToTrash(_ files: [ReviewableFile]) async -> [TrashedItem] {
        let home = home
        return await BackgroundWork.run(qos: .userInitiated) {
            files.compactMap { file in
                guard ReviewScanner.isStillTrashable(file, home: home) else { return nil }
                var resulting: NSURL?
                guard (try? FileManager.default.trashItem(at: file.url, resultingItemURL: &resulting)) != nil,
                      let trashed = resulting as URL?
                else { return nil }
                return TrashedItem(original: file.url, trashed: trashed, bytes: file.byteSize)
            }
        }
    }

    func putBack(_ items: [TrashedItem]) async -> [TrashedItem] {
        await BackgroundWork.run(qos: .userInitiated) {
            items.filter { item in
                let fileManager = FileManager.default
                guard Self.isInTrash(item.trashed),
                      !fileManager.fileExists(atPath: item.original.path),
                      fileManager.fileExists(atPath: item.trashed.path)
                else { return false }
                try? fileManager.createDirectory(
                    at: item.original.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                return (try? fileManager.moveItem(at: item.trashed, to: item.original)) != nil
            }
        }
    }

    func runningOwnerName(for target: Target) -> String? {
        guard !target.ownerBundleIDs.isEmpty else { return nil }
        return NSWorkspace.shared.runningApplications
            .first { $0.bundleIdentifier.map(target.ownerBundleIDs.contains) ?? false }?
            .localizedName
    }

    static func isInTrash(_ url: URL) -> Bool {
        url.standardizedFileURL.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }
}

final class DockerUsageCache: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: (usage: DockerUsage, date: Date)?
    private let lifetime: TimeInterval

    init(lifetime: TimeInterval = 30) {
        self.lifetime = lifetime
    }

    func value(_ load: () -> DockerUsage) -> DockerUsage {
        lock.lock()
        defer { lock.unlock() }
        if let cached, Date().timeIntervalSince(cached.date) < lifetime {
            return cached.usage
        }
        let usage = load()
        cached = (usage, Date())
        return usage
    }

    func invalidate() {
        lock.withLock { cached = nil }
    }
}
