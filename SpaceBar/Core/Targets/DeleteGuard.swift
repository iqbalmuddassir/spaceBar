import Foundation

enum DeleteGuard {
    enum Refusal: Error, Equatable {
        case unsafeLocation
        case changedSinceScan
        case outsideTarget
    }

    static let protectedHomeFolders = [
        "", "Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Public", "Applications",
        "Library", "Library/Application Support", "Library/Caches", "Library/Containers",
        "Library/Group Containers", "Library/Mobile Documents", "Library/Preferences", "Library/Keychains",
        ".ssh", ".gnupg", ".config"
    ]

    static func isEligibleRoot(_ url: URL, home: URL, temporaryDirectory: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let homePath = home.standardizedFileURL.path
        let tempPath = temporaryDirectory.standardizedFileURL.path
        if path == tempPath || path.hasPrefix(tempPath + "/") {
            return true
        }
        guard path.hasPrefix(homePath + "/") else { return false }
        let relative = String(path.dropFirst(homePath.count + 1))
        return !protectedHomeFolders.contains { $0.caseInsensitiveCompare(relative) == .orderedSame }
    }

    static func validate(_ root: GuardedPath, home: URL, temporaryDirectory: URL) throws {
        guard isEligibleRoot(root.url, home: home, temporaryDirectory: temporaryDirectory) else {
            throw Refusal.unsafeLocation
        }
        guard FileIdentity(root.url) == root.identity else {
            throw Refusal.changedSinceScan
        }
    }

    static func validate(_ item: URL, inside root: GuardedPath) throws {
        let itemPath = item.standardizedFileURL.path
        let rootPath = root.url.standardizedFileURL.path
        guard itemPath == rootPath || itemPath.hasPrefix(rootPath + "/") else {
            throw Refusal.outsideTarget
        }
        guard FileIdentity(root.url) == root.identity, FileIdentity(item) != nil else {
            throw Refusal.changedSinceScan
        }
    }
}
