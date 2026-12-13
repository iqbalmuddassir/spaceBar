import Foundation

enum DeleteTier: Int, CaseIterable, Comparable, Codable {
    case rebuilds
    case trash
    case permanent

    static func < (lhs: DeleteTier, rhs: DeleteTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var title: String {
        switch self {
        case .rebuilds: "Rebuilds itself"
        case .trash: "Goes to Trash"
        case .permanent: "Permanent"
        }
    }

    var sectionNote: String? {
        switch self {
        case .rebuilds: nil
        case .trash: "Can be put back"
        case .permanent: "Never ticked for you"
        }
    }

    var outcomeTitle: String {
        switch self {
        case .rebuilds: "Deleted, rebuilds itself"
        case .trash: "Moved to Trash, can be put back"
        case .permanent: "Gone for good"
        }
    }
}

enum TargetCategory: String, CaseIterable {
    case general
    case xcode
    case android
    case python
    case javascript
    case buildTools
    case devTools
    case aiTools
    case system
    case devices

    var title: String {
        switch self {
        case .general: "General"
        case .xcode: "Xcode"
        case .android: "Android"
        case .python: "Python"
        case .javascript: "JavaScript"
        case .buildTools: "Build tools"
        case .devTools: "Developer tools"
        case .aiTools: "AI tools"
        case .system: "System"
        case .devices: "Devices"
        }
    }
}

enum CommandAction: String, Codable {
    case emptyTrash
    case unavailableSimulators
    case unusedSimulatorRuntimes
    case dockerBuildCache
    case dockerImagesAndContainers
    case dockerVolumes
    case timeMachineSnapshots

    var location: String {
        switch self {
        case .emptyTrash: "Finder Trash"
        case .unavailableSimulators: "xcrun simctl delete unavailable"
        case .unusedSimulatorRuntimes: "xcrun simctl runtime delete"
        case .dockerBuildCache: "docker builder prune"
        case .dockerImagesAndContainers: "docker system prune"
        case .dockerVolumes: "docker volume prune"
        case .timeMachineSnapshots: "tmutil thinlocalsnapshots"
        }
    }
}

struct GuardedPath: Hashable {
    let url: URL
    let identity: FileIdentity

    init?(_ url: URL) {
        guard let identity = FileIdentity(url), identity.kind == .directory || identity.kind == .file else {
            return nil
        }
        self.url = url.standardizedFileURL
        self.identity = identity
    }
}

enum TargetPayload: Equatable {
    case paths([GuardedPath])
    case command(CommandAction)
}

struct Target: Identifiable, Equatable {
    let id: String
    let name: String
    let note: String
    let category: TargetCategory
    let tier: DeleteTier
    let activity: CleanupActivity
    let autoSelect: Bool
    let ownerBundleIDs: [String]
    let payload: TargetPayload

    var paths: [GuardedPath] {
        if case let .paths(paths) = payload {
            return paths
        }
        return []
    }

    var location: String {
        switch payload {
        case let .paths(paths):
            guard let first = paths.first else { return "" }
            let path = (first.url.path as NSString).abbreviatingWithTildeInPath
            return paths.count > 1 ? "\(path) and \(paths.count - 1) more" : path
        case let .command(action):
            return action.location
        }
    }

    var isSelectableByDefault: Bool {
        tier == .rebuilds && autoSelect
    }
}

enum TargetSource {
    case paths((DiscoveryContext) -> [URL])
    case cacheSweep
    case command(CommandAction)
}

struct TargetDefinition {
    let id: String
    let name: String
    let note: String
    let category: TargetCategory
    var tier: DeleteTier = .rebuilds
    var activity: CleanupActivity = .used
    var autoSelect = true
    var owners: [String] = []
    let source: TargetSource

    func resolved(with payload: TargetPayload) -> Target {
        Target(
            id: id,
            name: name,
            note: note,
            category: category,
            tier: tier,
            activity: activity,
            autoSelect: autoSelect,
            ownerBundleIDs: owners,
            payload: payload
        )
    }
}
