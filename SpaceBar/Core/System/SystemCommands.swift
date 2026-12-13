import AppKit
import Foundation

struct DockerUsage: Equatable {
    var buildCache: UInt64 = 0
    var imagesAndContainers: UInt64 = 0
    var volumes: UInt64 = 0

    static func parse(_ output: String) -> DockerUsage {
        var usage = DockerUsage()
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            guard fields.count == 2 else { continue }
            let type = fields[0].lowercased()
            let bytes = parseSize(String(fields[1].split(separator: "(").first ?? fields[1]))
            if type.contains("build cache") {
                usage.buildCache += bytes
            } else if type.contains("volume") {
                usage.volumes += bytes
            } else {
                usage.imagesAndContainers += bytes
            }
        }
        return usage
    }

    static func parseSize(_ raw: String) -> UInt64 {
        let text = raw.trimmingCharacters(in: .whitespaces).uppercased()
        let number = text.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(number) else { return 0 }
        let unit = text.dropFirst(number.count)
        let multiplier: Double = switch unit.first {
        case "T": 1e12
        case "G": 1e9
        case "M": 1e6
        case "K": 1e3
        default: 1
        }
        return UInt64(value * multiplier)
    }
}

struct SimulatorRuntime: Equatable {
    let id: String
    let bytes: UInt64
}

enum SystemCommands {
    static let unusedRuntimeDays = 30
    static let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")

    static func dockerUsage(docker: URL) -> DockerUsage {
        let output = Subprocess.run(docker, ["system", "df", "--format", "{{.Type}}\t{{.Reclaimable}}"], timeout: 20)
        return output.succeeded ? DockerUsage.parse(output.stdout) : DockerUsage()
    }

    static func unavailableSimulatorDirectories(home: URL) -> [URL] {
        let output = Subprocess.run("/usr/bin/xcrun", ["simctl", "list", "devices", "unavailable"], timeout: 20)
        guard output.succeeded else { return [] }
        let devices = home.appendingPathComponent("Library/Developer/CoreSimulator/Devices")
        let uuid = #/[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}/#
        return output.stdout.matches(of: uuid).map { devices.appendingPathComponent(String($0.output)) }
    }

    static func unusedSimulatorRuntimes(now: Date = Date()) -> [SimulatorRuntime] {
        let output = Subprocess.run("/usr/bin/xcrun", ["simctl", "runtime", "list", "-j"], timeout: 20)
        guard output.succeeded,
              let json = try? JSONSerialization.jsonObject(with: Data(output.stdout.utf8)) as? [String: [String: Any]]
        else { return [] }
        let cutoff = now.addingTimeInterval(-Double(unusedRuntimeDays) * RelativeAge.day)
        let formatter = ISO8601DateFormatter()
        return json.compactMap { id, runtime in
            guard runtime["deletable"] as? Bool == true else { return nil }
            if let lastUsed = (runtime["lastUsedAt"] as? String).flatMap(formatter.date(from:)), lastUsed >= cutoff {
                return nil
            }
            return SimulatorRuntime(id: id, bytes: UInt64(runtime["sizeBytes"] as? Int ?? 0))
        }
    }

    static func localSnapshots() -> (count: Int, purgeableBytes: UInt64) {
        let output = Subprocess.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"], timeout: 15)
        guard output.succeeded else { return (0, 0) }
        let count = output.stdout.split(separator: "\n").filter { $0.hasPrefix("com.apple.TimeMachine") }.count
        guard count > 0 else { return (0, 0) }
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let available = values.volumeAvailableCapacity,
              let important = values.volumeAvailableCapacityForImportantUsage,
              important > Int64(available)
        else { return (count, 0) }
        return (count, UInt64(important - Int64(available)))
    }

    static func trashSize() -> TargetSize {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: trashURL,
            includingPropertiesForKeys: [.addedToDirectoryDateKey, .contentModificationDateKey]
        ) else { return TargetSize(itemCount: finderTrashCount()) }
        let newest = items.compactMap { item -> Date? in
            let values = try? item.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
            return values?.addedToDirectoryDate ?? values?.contentModificationDate
        }.max()
        return TargetSize(bytes: DirectorySizer.size(of: items), itemCount: items.count, lastTouched: newest)
    }

    static func emptyTrashWithFinder() -> FinderResult {
        let script = "tell application \"Finder\" to if (count of items of trash) > 0 then empty the trash"
        let output = Subprocess.run("/usr/bin/osascript", ["-e", script], timeout: 300)
        if output.succeeded {
            return .done
        }
        return isAutomationDenial(output.stderr) ? .notAllowed : .failed
    }

    enum FinderResult {
        case done
        case notAllowed
        case failed
    }

    static func isAutomationDenial(_ message: String) -> Bool {
        let lower = message.lowercased()
        return ["not authorized", "-1743", "not allowed to send", "not allowed assistive"]
            .contains { lower.contains($0) }
    }

    static func hasFullDiskAccess(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        ["Library/Safari", "Library/Mail"].contains { relative in
            (try? FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent(relative).path)) != nil
        }
    }

    @MainActor
    static func openPrivacySettings(_ pane: PrivacyPane) {
        let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(pane.rawValue)")
        if let url {
            NSWorkspace.shared.open(url)
        }
    }

    enum PrivacyPane: String {
        case fullDiskAccess = "Privacy_AllFiles"
        case automation = "Privacy_Automation"
    }

    private static func finderTrashCount() -> Int? {
        let script = "tell application \"Finder\" to return (count of items of trash) as string"
        let output = Subprocess.run("/usr/bin/osascript", ["-e", script], timeout: 15)
        return output.succeeded ? Int(output.stdout) : nil
    }
}
