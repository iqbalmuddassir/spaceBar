import Foundation

enum TargetCatalog {
    static let all: [TargetDefinition] = general + xcode + android + javascript + python + buildTools
        + devTools + docker + aiTools + system

    static let sweepSkippedNames: Set<String> = ["CloudKit", "FamilyCircle", "GameKit"]

    static let electronCaches = ["Cache", "Code Cache", "GPUCache", "DawnWebGPUCache", "DawnGraphiteCache"]

    static let general: [TargetDefinition] = [
        TargetDefinition(
            id: "app-caches",
            name: "App caches",
            note: "Apps rebuild their caches on the next launch. First launches may be slower.",
            category: .general,
            source: .cacheSweep
        ),
        TargetDefinition(
            id: "user-temp",
            name: "Temporary files",
            note: "Regenerated as needed. Quit apps that are writing large temporary files first.",
            category: .general,
            autoSelect: false,
            source: .paths { [$0.temporaryDirectory] }
        )
    ]

    static let xcode: [TargetDefinition] = [
        TargetDefinition(
            id: "xcode-derived",
            name: "Xcode DerivedData",
            note: "Xcode rebuilds it on the next build.",
            category: .xcode,
            activity: .built,
            owners: [TargetOwner.xcode],
            source: .paths { [$0.xcode.appendingPathComponent("DerivedData")] }
        ),
        TargetDefinition(
            id: "xcode-archives",
            name: "Xcode archives",
            note: "Archived builds. Keep the ones you still need for distribution or crash symbols.",
            category: .xcode,
            tier: .trash,
            activity: .built,
            owners: [TargetOwner.xcode],
            source: .paths { [$0.xcode.appendingPathComponent("Archives")] }
        ),
        TargetDefinition(
            id: "xcode-devicesupport",
            name: "Xcode device support",
            note: "Symbol files download again when you connect a device.",
            category: .xcode,
            activity: .downloaded,
            owners: [TargetOwner.xcode],
            source: .paths { [$0.xcode.appendingPathComponent("iOS DeviceSupport")] }
        ),
        TargetDefinition(
            id: "xcode-previews",
            name: "SwiftUI preview devices",
            note: "Hidden simulator copies used by canvas previews. Recreated on the next preview.",
            category: .xcode,
            activity: .built,
            owners: [TargetOwner.xcode],
            source: .paths { [$0.xcode.appendingPathComponent("UserData/Previews")] }
        ),
        TargetDefinition(
            id: "xcode-documentation-cache",
            name: "Xcode documentation cache",
            note: "Offline documentation indexes again in the background.",
            category: .xcode,
            activity: .downloaded,
            owners: [TargetOwner.xcode],
            source: .paths { [$0.xcode.appendingPathComponent("DocumentationCache")] }
        ),
        TargetDefinition(
            id: "xcode-coding-assistant",
            name: "Xcode coding assistant cache",
            note: "Model and index cache for the coding assistant. Rebuilt on demand.",
            category: .xcode,
            activity: .downloaded,
            owners: [TargetOwner.xcode],
            source: .paths { [$0.xcode.appendingPathComponent("CodingAssistant")] }
        ),
        TargetDefinition(
            id: "coresimulator-cache",
            name: "Simulator caches",
            note: "Separate from your simulator devices. Regenerated automatically.",
            category: .xcode,
            owners: [TargetOwner.simulator],
            source: .paths { [$0.home("Library/Developer/CoreSimulator/Caches")] }
        ),
        TargetDefinition(
            id: "simctl-unavailable",
            name: "Unavailable simulators",
            note: "Only removes simulator devices Xcode already marks as unavailable.",
            category: .xcode,
            activity: .booted,
            owners: [TargetOwner.simulator],
            source: .command(.unavailableSimulators)
        ),
        TargetDefinition(
            id: "simctl-unused-runtimes",
            name: "Unused simulator runtimes",
            note: "Runtimes not used in 30 days. Xcode downloads one again when you need it. "
                + "macOS may take a while to hand the space back.",
            category: .xcode,
            activity: .downloaded,
            source: .command(.unusedSimulatorRuntimes)
        ),
        TargetDefinition(
            id: "cocoapods",
            name: "CocoaPods cache",
            note: "Pod installs download cached specs and pods again.",
            category: .xcode,
            activity: .downloaded,
            source: .paths { [$0.caches.appendingPathComponent("CocoaPods")] }
        ),
        TargetDefinition(
            id: "swiftpm",
            name: "Swift Package Manager cache",
            note: "SwiftPM fetches packages again as needed.",
            category: .xcode,
            activity: .downloaded,
            source: .paths { [$0.caches.appendingPathComponent("org.swift.swiftpm")] }
        )
    ]

    static let android: [TargetDefinition] = [
        TargetDefinition(
            id: "gradle-caches",
            name: "Gradle caches",
            note: "The next Gradle build downloads dependencies again.",
            category: .android,
            activity: .built,
            owners: [TargetOwner.androidStudio],
            source: .paths { [$0.home(".gradle/caches")] }
        ),
        TargetDefinition(
            id: "android-avds",
            name: "Android virtual devices",
            note: "Emulator devices and their data. You would need to create them again.",
            category: .android,
            tier: .trash,
            activity: .booted,
            owners: [TargetOwner.androidStudio],
            source: .paths { [$0.home(".android/avd")] }
        ),
        TargetDefinition(
            id: "android-emulator-cache",
            name: "Android emulator cache",
            note: "The emulator and adb regenerate it as needed.",
            category: .android,
            owners: [TargetOwner.androidStudio],
            source: .paths { [$0.home(".android/cache")] }
        ),
        TargetDefinition(
            id: "android-studio-logs",
            name: "Android Studio logs",
            note: "Log files only. Android Studio writes new ones on the next launch.",
            category: .android,
            owners: [TargetOwner.androidStudio],
            source: .paths { $0.children(of: $0.home("Library/Logs"), prefixed: "AndroidStudio") }
        ),
        TargetDefinition(
            id: "android-studio-captures",
            name: "Android Studio captures and heap dumps",
            note: "Profiler captures and heap dumps. Indexes and local history are left alone.",
            category: .android,
            tier: .trash,
            activity: .captured,
            owners: [TargetOwner.androidStudio],
            source: .paths { context in
                context.children(of: context.caches.appendingPathComponent("Google"), prefixed: "AndroidStudio")
                    .flatMap { [$0.appendingPathComponent("captures"), $0.appendingPathComponent("heapdumps")] }
            }
        ),
        TargetDefinition(
            id: "android-studio-oom-heap-dump",
            name: "Android Studio crash heap dump",
            note: "Written when Android Studio ran out of memory.",
            category: .android,
            tier: .trash,
            activity: .captured,
            source: .paths { [$0.home.appendingPathComponent("java_error_in_studio.hprof")] }
        )
    ]

    static func editorTargets(
        idPrefix: String,
        name: String,
        folder: String,
        owner: String,
        category: TargetCategory,
        cacheFolders: [String]
    ) -> [TargetDefinition] {
        [
            TargetDefinition(
                id: "\(idPrefix)-cache",
                name: "\(name) cache",
                note: "\(name) rebuilds its caches on the next launch.",
                category: category,
                owners: [owner],
                source: .paths { context in cacheFolders.map { context.appSupport("\(folder)/\($0)") } }
            ),
            TargetDefinition(
                id: "\(idPrefix)-logs",
                name: "\(name) logs",
                note: "Log files only. \(name) writes new ones as needed.",
                category: category,
                source: .paths { [$0.appSupport("\(folder)/logs")] }
            ),
            TargetDefinition(
                id: "\(idPrefix)-backups",
                name: "\(name) file backups",
                note: "Copies of edited files kept outside version control. You may need them to recover unsaved work.",
                category: category,
                tier: .trash,
                activity: .backedUp,
                source: .paths { [$0.appSupport("\(folder)/Backups")] }
            )
        ]
    }
}

enum TargetOwner {
    static let xcode = "com.apple.dt.Xcode"
    static let simulator = "com.apple.iphonesimulator"
    static let androidStudio = "com.google.android.studio"
    static let vscode = "com.microsoft.VSCode"
    static let cursor = "com.todesktop.230313mzl4w4u92"
    static let windsurf = "com.exafunction.windsurf"
    static let claude = "com.anthropic.claudefordesktop"
}
