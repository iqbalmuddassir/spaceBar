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

struct LiveCleanupEngine: CleanupEngine {
    let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
    let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true).standardizedFileURL

    private var measurer: Measurer {
        Measurer(home: home, docker: ToolLocator(home: home).url(for: "docker"))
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
                guard !fileManager.fileExists(atPath: item.original.path),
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
}
