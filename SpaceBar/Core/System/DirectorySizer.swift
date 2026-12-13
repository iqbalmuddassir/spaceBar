import Foundation

enum DirectorySizer {
    static func size(of urls: [URL]) -> UInt64 {
        guard urls.count > 1 else { return urls.first.map(size(of:)) ?? 0 }
        var totals = [UInt64](repeating: 0, count: urls.count)
        totals.withUnsafeMutableBufferPointer { buffer in
            DispatchQueue.concurrentPerform(iterations: urls.count) { index in
                buffer[index] = size(of: urls[index])
            }
        }
        return totals.reduce(0, +)
    }

    static func size(of url: URL) -> UInt64 {
        switch FileIdentity(url)?.kind {
        case .directory:
            diskUsage(url) ?? enumeratedSize(url)
        case .file:
            allocatedSize(url)
        default:
            0
        }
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

    private static func diskUsage(_ url: URL) -> UInt64? {
        let output = Subprocess.run("/usr/bin/du", ["-sk", url.path], timeout: 300)
        guard output.succeeded,
              let field = output.stdout.split(whereSeparator: { $0 == "\t" || $0 == " " }).first,
              let kilobytes = UInt64(field)
        else { return nil }
        return kilobytes * 1024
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
