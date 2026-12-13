import Foundation

enum DirectorySizer {
    static func size(of urls: [URL]) -> UInt64 {
        var directories: [URL] = []
        var total: UInt64 = 0
        for url in urls {
            switch FileIdentity(url)?.kind {
            case .directory: directories.append(url)
            case .file: total += allocatedSize(url)
            default: break
            }
        }
        guard !directories.isEmpty else { return total }
        if let measured = diskUsage(directories) {
            return total + measured
        }
        return total + directories.reduce(0) { $0 + enumeratedSize($1) }
    }

    static func size(of url: URL) -> UInt64 {
        size(of: [url])
    }

    static func newestModification(in urls: [URL], sampleLimit: Int = 400) -> Date? {
        var newest: Date?
        var samples = 0
        for url in urls where samples < sampleLimit {
            newest = later(newest, modificationDate(of: url))
            samples += 1
            guard FileIdentity(url)?.kind == .directory,
                  let enumerator = FileManager.default.enumerator(
                      at: url,
                      includingPropertiesForKeys: [.contentModificationDateKey],
                      options: [.skipsHiddenFiles]
                  ) else { continue }
            for case let child as URL in enumerator {
                guard samples < sampleLimit else { break }
                newest = later(newest, modificationDate(of: child))
                samples += 1
            }
        }
        return newest
    }

    private static func later(_ lhs: Date?, _ rhs: Date?) -> Date? {
        guard let lhs else { return rhs }
        guard let rhs else { return lhs }
        return max(lhs, rhs)
    }

    private static func modificationDate(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private static func allocatedSize(_ url: URL) -> UInt64 {
        let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        return UInt64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
    }

    private static func diskUsage(_ urls: [URL]) -> UInt64? {
        let output = Subprocess.run("/usr/bin/du", ["-sk", "--"] + urls.map(\.path), timeout: 300)
        guard !output.timedOut, output != .notLaunched else { return nil }
        let kilobytes = output.stdout.split(separator: "\n").compactMap { line in
            line.split(whereSeparator: { $0 == "\t" || $0 == " " }).first.flatMap { UInt64($0) }
        }
        guard !kilobytes.isEmpty else { return nil }
        return kilobytes.reduce(0, +) * 1024
    }

    private static func enumeratedSize(_ url: URL) -> UInt64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else {
            return 0
        }
        var total: UInt64 = 0
        for case let child as URL in enumerator {
            guard let values = try? child.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else {
                continue
            }
            total += UInt64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }
}
