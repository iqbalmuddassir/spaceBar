import Foundation

struct ToolLocator {
    let home: URL

    func url(for tool: String) -> URL? {
        directories(for: tool)
            .map { URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent(tool) }
            .first(where: Self.isTrustedExecutable)
    }

    private func directories(for tool: String) -> [String] {
        let common = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
        switch tool {
        case "docker":
            return common + [
                home.appendingPathComponent(".docker/bin").path,
                home.appendingPathComponent(".orbstack/bin").path,
                "/Applications/Docker.app/Contents/Resources/bin"
            ]
        case "go":
            return common + ["/usr/local/go/bin", "/opt/homebrew/opt/go/bin"]
        case "pnpm":
            return common + [home.appendingPathComponent("Library/pnpm").path]
        default:
            return common
        }
    }

    static func isTrustedExecutable(_ url: URL) -> Bool {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return false }
        let isRegularFile = info.st_mode & 0o170000 == 0o100000
        let isWorldWritable = info.st_mode & 0o002 != 0
        let isOwnedByUserOrRoot = info.st_uid == 0 || info.st_uid == getuid()
        return isRegularFile && !isWorldWritable && isOwnedByUserOrRoot && access(url.path, X_OK) == 0
    }
}
