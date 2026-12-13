import Foundation

final class DiscoveryContext {
    let home: URL
    let temporaryDirectory: URL
    let environment: [String: String]
    let tools: ToolLocator
    private let fileManager = FileManager.default
    private lazy var dockerIsRunning = dockerURL.map { Subprocess.run($0, ["info"], timeout: 8).succeeded } ?? false
    lazy var dockerURL = tools.url(for: "docker")

    init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        temporaryDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.home = home.standardizedFileURL
        self.temporaryDirectory = temporaryDirectory.standardizedFileURL
        self.environment = environment
        tools = ToolLocator(home: home)
    }

    var caches: URL {
        home("Library/Caches")
    }

    var xcode: URL {
        home("Library/Developer/Xcode")
    }

    func home(_ relativePath: String) -> URL {
        home.appendingPathComponent(relativePath, isDirectory: true)
    }

    func appSupport(_ relativePath: String) -> URL {
        home("Library/Application Support/" + relativePath)
    }

    func exists(_ url: URL) -> Bool {
        fileManager.fileExists(atPath: url.path)
    }

    func firstExisting(_ urls: [URL]) -> [URL] {
        urls.first(where: exists).map { [$0] } ?? []
    }

    func children(of directory: URL, prefixed prefix: String) -> [URL] {
        contents(of: directory).filter { $0.lastPathComponent.lowercased().hasPrefix(prefix.lowercased()) }
    }

    func contents(of directory: URL) -> [URL] {
        (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
    }

    func environmentDirectory(_ key: String, requiring component: String, fallback: URL) -> URL {
        guard let value = environment[key], !value.isEmpty else { return fallback }
        return constrained(URL(fileURLWithPath: value, isDirectory: true), requiring: component) ?? fallback
    }

    func toolDirectory(_ tool: String, _ arguments: [String], requiring component: String) -> URL? {
        guard let executable = tools.url(for: tool) else { return nil }
        let output = Subprocess.run(executable, arguments, timeout: 10)
        guard output.succeeded, !output.stdout.isEmpty else { return nil }
        return constrained(URL(fileURLWithPath: output.stdout, isDirectory: true), requiring: component)
    }

    func isAvailable(_ action: CommandAction) -> Bool {
        switch action {
        case .emptyTrash:
            true
        case .unavailableSimulators:
            exists(home("Library/Developer/CoreSimulator/Devices"))
        case .unusedSimulatorRuntimes:
            exists(xcode)
        case .dockerBuildCache, .dockerImagesAndContainers, .dockerVolumes:
            dockerIsRunning
        case .timeMachineSnapshots:
            true
        }
    }

    func cacheSweep(excluding claimed: Set<String>) -> [URL] {
        contents(of: caches).filter { url in
            let name = url.lastPathComponent
            let path = url.standardizedFileURL.path
            return !name.hasPrefix(".")
                && !name.hasPrefix("com.apple.")
                && !TargetCatalog.sweepSkippedNames.contains(name)
                && !claimed.contains { $0 == path || $0.hasPrefix(path + "/") }
        }
    }

    private func constrained(_ url: URL, requiring component: String) -> URL? {
        let standardized = url.standardizedFileURL
        let hasComponent = standardized.pathComponents.contains { $0.lowercased() == component.lowercased() }
        guard hasComponent, DeleteGuard.isEligibleRoot(standardized, home: home, temporaryDirectory: temporaryDirectory)
        else { return nil }
        return standardized
    }
}

enum TargetDiscovery {
    static func discover(
        _ definitions: [TargetDefinition] = TargetCatalog.all,
        in context: DiscoveryContext = DiscoveryContext()
    ) -> [Target] {
        var targets: [Target] = []
        var sweep: TargetDefinition?

        for definition in definitions {
            switch definition.source {
            case let .paths(resolve):
                let paths = guardedPaths(resolve(context), in: context)
                if !paths.isEmpty {
                    targets.append(definition.resolved(with: .paths(paths)))
                }
            case .cacheSweep:
                sweep = definition
            case let .command(action):
                if context.isAvailable(action) {
                    targets.append(definition.resolved(with: .command(action)))
                }
            }
        }

        if let sweep {
            let claimed = Set(targets.flatMap(\.paths).map(\.url.path))
            let paths = guardedPaths(context.cacheSweep(excluding: claimed), in: context)
            if !paths.isEmpty {
                targets.append(sweep.resolved(with: .paths(paths)))
            }
        }
        return targets
    }

    private static func guardedPaths(_ urls: [URL], in context: DiscoveryContext) -> [GuardedPath] {
        var seen = Set<String>()
        return urls.compactMap { url in
            guard DeleteGuard.isEligibleRoot(url, home: context.home, temporaryDirectory: context.temporaryDirectory),
                  let guarded = GuardedPath(url),
                  seen.insert(guarded.url.path).inserted
            else { return nil }
            return guarded
        }
    }
}
