import Foundation

enum ReviewSortOrder: String, CaseIterable, Identifiable {
    case largest
    case newest
    case name

    var id: String {
        rawValue
    }

    var label: String {
        switch self {
        case .largest: "Largest"
        case .newest: "Newest"
        case .name: "Name"
        }
    }

    func areInIncreasingOrder(_ lhs: ReviewableFile, _ rhs: ReviewableFile) -> Bool {
        switch self {
        case .largest: lhs.byteSize > rhs.byteSize
        case .newest: lhs.modified > rhs.modified
        case .name: lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }
}

enum ReviewableFileKind: String, CaseIterable, Identifiable {
    case screenshot
    case recording
    case installer
    case buildArtifact

    var id: String {
        rawValue
    }

    var label: String {
        switch self {
        case .screenshot: "Screenshot"
        case .recording: "Recording"
        case .installer: "Installer"
        case .buildArtifact: "Build folder"
        }
    }

    var pluralLabel: String {
        switch self {
        case .screenshot: "screenshots"
        case .recording: "recordings"
        case .installer: "installers"
        case .buildArtifact: "build folders"
        }
    }
}

enum ReviewCategory: String, CaseIterable, Identifiable {
    case screenshotsAndRecordings
    case installerPackages
    case projectBuildFiles

    var id: String {
        rawValue
    }

    var kinds: [ReviewableFileKind] {
        switch self {
        case .screenshotsAndRecordings: [.screenshot, .recording]
        case .installerPackages: [.installer]
        case .projectBuildFiles: [.buildArtifact]
        }
    }

    var title: String {
        switch self {
        case .screenshotsAndRecordings: "Screenshots and recordings"
        case .installerPackages: "Installers"
        case .projectBuildFiles: "Project build folders"
        }
    }

    var symbolName: String {
        switch self {
        case .screenshotsAndRecordings: "photo.on.rectangle.angled"
        case .installerPackages: "shippingbox"
        case .projectBuildFiles: "hammer"
        }
    }

    var checkedLocations: String {
        switch self {
        case .screenshotsAndRecordings: "Checked Desktop, Pictures, Movies and Downloads."
        case .installerPackages: "Checked Downloads and Desktop."
        case .projectBuildFiles: "Checked your project folders for build folders over 10 MB."
        }
    }

    var settingsID: String {
        "review-\(rawValue)"
    }
}

struct ReviewableFile: Identifiable, Hashable {
    let url: URL
    let kind: ReviewableFileKind
    let byteSize: UInt64
    let modified: Date
    let identity: FileIdentity?
    var projectName: String?
    var detailLabel: String?
    var regenerationNote: String?

    init(
        url: URL,
        kind: ReviewableFileKind,
        byteSize: UInt64,
        modified: Date,
        projectName: String? = nil,
        detailLabel: String? = nil,
        regenerationNote: String? = nil
    ) {
        self.url = url
        self.kind = kind
        self.byteSize = byteSize
        self.modified = modified
        self.projectName = projectName
        self.detailLabel = detailLabel
        self.regenerationNote = regenerationNote
        identity = FileIdentity(url)
    }

    var id: URL {
        url
    }

    var displayName: String {
        projectName.map { "\($0) / \(url.lastPathComponent)" } ?? url.lastPathComponent
    }

    var subtitle: String {
        detailLabel ?? kind.label
    }

    var folderLabel: String? {
        guard projectName != nil else { return nil }
        return (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}
