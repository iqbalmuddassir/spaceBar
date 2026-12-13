import Foundation

extension TargetCatalog {
    static let devTools: [TargetDefinition] = [
        TargetDefinition(
            id: "homebrew",
            name: "Homebrew cache",
            note: "Downloaded bottles and source archives are fetched again when needed.",
            category: .devTools,
            activity: .downloaded,
            source: .paths { [$0.caches.appendingPathComponent("Homebrew")] }
        )
    ] + editorTargets(
        idPrefix: "vscode",
        name: "VS Code",
        folder: "Code",
        owner: TargetOwner.vscode,
        category: .devTools,
        cacheFolders: ["Cache", "Code Cache", "GPUCache", "CachedData", "CachedExtensionVSIXs"]
    )

    static let docker: [TargetDefinition] = [
        TargetDefinition(
            id: "docker-build-cache",
            name: "Docker build cache",
            note: "Only the build cache. Images, containers and volumes are kept.",
            category: .devTools,
            activity: .built,
            source: .command(.dockerBuildCache)
        ),
        TargetDefinition(
            id: "docker-images",
            name: "Docker images and stopped containers",
            note: "Removes stopped containers, unused networks and images no container uses. Volumes are kept.",
            category: .devTools,
            tier: .permanent,
            source: .command(.dockerImagesAndContainers)
        ),
        TargetDefinition(
            id: "docker-volumes",
            name: "Docker volumes",
            note: "Removes every volume no container uses. Local databases kept in volumes are lost.",
            category: .devTools,
            tier: .permanent,
            source: .command(.dockerVolumes)
        )
    ]

    static let aiTools: [TargetDefinition] = [
        TargetDefinition(
            id: "claude-desktop-cache",
            name: "Claude desktop cache",
            note: "Claude rebuilds these caches on the next launch.",
            category: .aiTools,
            owners: [TargetOwner.claude],
            source: .paths { context in electronCaches.map { context.appSupport("Claude/\($0)") } }
        ),
        TargetDefinition(
            id: "claude-desktop-crashpad",
            name: "Claude desktop crash reports",
            note: "Only useful for debugging past crashes.",
            category: .aiTools,
            activity: .recorded,
            source: .paths { [$0.appSupport("Claude/Crashpad")] }
        ),
        TargetDefinition(
            id: "claude-code-cli-cache",
            name: "Claude Code CLI cache",
            note: "The CLI rebuilds its module cache on the next run.",
            category: .aiTools,
            source: .paths { [$0.caches.appendingPathComponent("claude-cli-nodejs")] }
        ),
        TargetDefinition(
            id: "ollama-cache",
            name: "Ollama cache",
            note: "Cached model files download again the next time you run a model.",
            category: .aiTools,
            activity: .downloaded,
            source: .paths { [$0.caches.appendingPathComponent("ollama")] }
        ),
        TargetDefinition(
            id: "continue-cache",
            name: "Continue cache",
            note: "Continue rebuilds its embedding and context cache on next use.",
            category: .aiTools,
            source: .paths { [$0.home(".continue/cache")] }
        ),
        TargetDefinition(
            id: "codex-cache",
            name: "Codex CLI cache",
            note: "Codex rebuilds its cache on the next run.",
            category: .aiTools,
            source: .paths { [$0.home(".codex/cache")] }
        )
    ] + editorTargets(
        idPrefix: "cursor",
        name: "Cursor",
        folder: "Cursor",
        owner: TargetOwner.cursor,
        category: .aiTools,
        cacheFolders: electronCaches + [
            "CachedData",
            "CachedExtensionVSIXs",
            "CachedProfilesData",
            "CachedConfigurations"
        ]
    ) + editorTargets(
        idPrefix: "windsurf",
        name: "Windsurf",
        folder: "Windsurf",
        owner: TargetOwner.windsurf,
        category: .aiTools,
        cacheFolders: ["Cache", "Code Cache", "GPUCache", "CachedData", "CachedExtensionVSIXs"]
    )

    static let system: [TargetDefinition] = [
        TargetDefinition(
            id: "diagnostic-reports",
            name: "Diagnostic and crash reports",
            note: "Only useful for debugging past crashes and hangs.",
            category: .system,
            activity: .recorded,
            source: .paths { [$0.home("Library/Logs/DiagnosticReports")] }
        ),
        TargetDefinition(
            id: "mobilesync-backups",
            name: "iPhone and iPad backups",
            note: "Local device backups made in Finder. Make a fresh backup before you restore a device.",
            category: .devices,
            tier: .trash,
            activity: .backedUp,
            source: .paths { [$0.appSupport("MobileSync/Backup")] }
        ),
        TargetDefinition(
            id: "tm-local-snapshots",
            name: "Time Machine local snapshots",
            note: "Thins snapshots stored on this Mac. Backups on your backup disk are not touched.",
            category: .system,
            tier: .permanent,
            activity: .recorded,
            source: .command(.timeMachineSnapshots)
        ),
        TargetDefinition(
            id: "empty-trash",
            name: "Empty Trash",
            note: "Everything in the Trash is deleted and cannot be put back.",
            category: .system,
            tier: .permanent,
            activity: .trashed,
            source: .command(.emptyTrash)
        )
    ]
}
