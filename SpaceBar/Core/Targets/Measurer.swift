import Foundation

struct TargetSize: Equatable {
    var bytes: UInt64 = 0
    var itemCount: Int?
    var lastTouched: Date?

    var hasContent: Bool {
        bytes > 0 || (itemCount ?? 0) > 0
    }
}

struct Measurer {
    let home: URL
    let docker: URL?
    let dockerUsage: () -> DockerUsage

    init(home: URL, docker: URL?, dockerUsage: (() -> DockerUsage)? = nil) {
        self.home = home
        self.docker = docker
        self.dockerUsage = dockerUsage ?? { docker.map(SystemCommands.dockerUsage(docker:)) ?? DockerUsage() }
    }

    func measure(_ target: Target) -> TargetSize {
        switch target.payload {
        case let .paths(paths):
            let urls = paths.map(\.url)
            return TargetSize(
                bytes: DirectorySizer.size(of: urls),
                lastTouched: DirectorySizer.newestModification(in: urls)
            )
        case let .command(action):
            return measure(action)
        }
    }

    private func measure(_ action: CommandAction) -> TargetSize {
        switch action {
        case .emptyTrash:
            return SystemCommands.trashSize()
        case .unavailableSimulators:
            let devices = SystemCommands.unavailableSimulatorDirectories(home: home)
            return TargetSize(bytes: DirectorySizer.size(of: devices), itemCount: devices.count)
        case .unusedSimulatorRuntimes:
            let runtimes = SystemCommands.unusedSimulatorRuntimes()
            return TargetSize(bytes: runtimes.reduce(0) { $0 + $1.bytes }, itemCount: runtimes.count)
        case .dockerBuildCache:
            return TargetSize(bytes: dockerUsage().buildCache)
        case .dockerImagesAndContainers:
            return TargetSize(bytes: dockerUsage().imagesAndContainers)
        case .dockerVolumes:
            return TargetSize(bytes: dockerUsage().volumes)
        case .timeMachineSnapshots:
            let snapshots = SystemCommands.localSnapshots()
            return TargetSize(bytes: snapshots.purgeableBytes, itemCount: snapshots.count)
        }
    }
}
