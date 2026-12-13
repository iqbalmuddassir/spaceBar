import Foundation

enum ReviewScanner {
    static func scan(
        _ category: ReviewCategory,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [ReviewableFile] {
        guard category != .projectBuildFiles else { return BuildArtifactScanner.scan() }
        let kinds = Set(category.kinds)
        var seen = Set<String>()
        var files: [ReviewableFile] = []
        for directory in searchDirectories(for: category, home: home) {
            collect(in: directory, depth: depthLimit(for: directory), kinds: kinds, seen: &seen, into: &files)
        }
        return files.sorted { $0.modified > $1.modified }
    }

    static func classify(_ url: URL) -> ReviewableFileKind? {
        let name = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        let isRecordingName = ["screen recording", "screen_recording", "screenrecording"].contains(where: name.contains)
        let isScreenshotName = ["screenshot", "screen shot", "screen_shot"].contains(where: name.contains)
        if isRecordingName, ["mov", "mp4", "m4v"].contains(ext) {
            return .recording
        }
        if isScreenshotName, ["png", "jpg", "jpeg", "heic"].contains(ext) {
            return .screenshot
        }
        if ["dmg", "pkg", "iso"].contains(ext) {
            return .installer
        }
        return nil
    }

    static func isStillTrashable(
        _ file: ReviewableFile,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        guard let identity = file.identity, FileIdentity(file.url) == identity,
              DeleteGuard.isEligibleRoot(file.url, home: home, temporaryDirectory: URL(fileURLWithPath: "/nonexistent"))
        else { return false }
        if file.kind == .buildArtifact {
            return identity.kind == .directory
                && !file.url.path.hasPrefix(home.path + "/Library/")
                && BuildArtifactRule.knownDirectoryNames.contains(file.url.lastPathComponent.lowercased())
        }
        return identity.kind == .file && classify(file.url) == file.kind
    }

    private static func searchDirectories(for category: ReviewCategory, home: URL) -> [URL] {
        var directories: [URL] = switch category {
        case .screenshotsAndRecordings:
            ["Desktop", "Pictures", "Pictures/Screenshots", "Movies", "Downloads"]
                .map { home.appendingPathComponent($0) }
        case .installerPackages:
            ["Downloads", "Desktop"].map { home.appendingPathComponent($0) }
        case .projectBuildFiles:
            []
        }
        let custom = category == .screenshotsAndRecordings ? screenCaptureLocation() : nil
        if let custom, custom.path.hasPrefix(home.path + "/") {
            directories.append(custom)
        }
        var seen = Set<String>()
        return directories
            .filter { !MediaLibrary.isProtected($0) }
            .filter { seen.insert($0.standardizedFileURL.path).inserted && FileIdentity($0)?.kind == .directory }
    }

    private static func collect(
        in directory: URL,
        depth maxDepth: Int,
        kinds: Set<ReviewableFileKind>,
        seen: inout Set<String>,
        into files: inout [ReviewableFile]
    ) {
        var stack = [(url: directory, depth: 0)]
        while let current = stack.popLast() {
            let children = (try? FileManager.default.contentsOfDirectory(
                at: current.url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )) ?? []
            let visible = children.filter { !MediaLibrary.isProtected($0) }
            for child in visible where seen.insert(child.standardizedFileURL.path).inserted {
                let values = try? child.resourceValues(forKeys: [
                    .isRegularFileKey,
                    .totalFileAllocatedSizeKey,
                    .contentModificationDateKey
                ])
                if values?.isRegularFile == true {
                    guard let kind = classify(child), kinds.contains(kind), let size = values?.totalFileAllocatedSize,
                          size > 0
                    else {
                        continue
                    }
                    files.append(ReviewableFile(
                        url: child.standardizedFileURL,
                        kind: kind,
                        byteSize: UInt64(size),
                        modified: values?.contentModificationDate ?? .distantPast
                    ))
                } else if current.depth < maxDepth {
                    stack.append((child, current.depth + 1))
                }
            }
        }
    }

    private static func depthLimit(for directory: URL) -> Int {
        ["pictures", "movies", "screenshots"].contains(directory.lastPathComponent.lowercased()) ? 2 : 1
    }

    private static func screenCaptureLocation() -> URL? {
        guard let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
              !path.isEmpty
        else {
            return nil
        }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }
}
