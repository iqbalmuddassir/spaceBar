import Foundation

extension TargetCatalog {
    static let javascript: [TargetDefinition] = [
        TargetDefinition(
            id: "npm",
            name: "npm cache",
            note: "npm rebuilds its package cache on demand.",
            category: .javascript,
            activity: .downloaded,
            source: .paths { [$0.home(".npm/_cacache")] }
        ),
        TargetDefinition(
            id: "pnpm-store",
            name: "pnpm store",
            note: "Shared package store. Projects may need a fresh pnpm install.",
            category: .javascript,
            activity: .downloaded,
            autoSelect: false,
            source: .paths { context in
                context.toolDirectory("pnpm", ["store", "path"], requiring: "pnpm").map { [$0] } ?? []
            }
        ),
        TargetDefinition(
            id: "yarn-cache",
            name: "Yarn cache",
            note: "Yarn downloads cached packages again as needed.",
            category: .javascript,
            activity: .downloaded,
            source: .paths { [$0.caches.appendingPathComponent("Yarn")] }
        ),
        TargetDefinition(
            id: "bun-cache",
            name: "Bun cache",
            note: "Bun downloads packages into its cache again as needed.",
            category: .javascript,
            activity: .downloaded,
            source: .paths { [$0.home(".bun/install/cache")] }
        ),
        TargetDefinition(
            id: "node-gyp-cache",
            name: "node-gyp cache",
            note: "Downloaded again the next time a native module builds.",
            category: .javascript,
            activity: .downloaded,
            source: .paths { [$0.home(".node-gyp")] }
        )
    ]

    static let python: [TargetDefinition] = [
        TargetDefinition(
            id: "pip",
            name: "pip cache",
            note: "pip downloads wheels and packages again as needed.",
            category: .python,
            activity: .downloaded,
            source: .paths { [$0.caches.appendingPathComponent("pip")] }
        ),
        TargetDefinition(
            id: "uv-cache",
            name: "uv cache",
            note: "uv downloads Python packages into its cache again.",
            category: .python,
            activity: .downloaded,
            source: .paths { context in
                [context.environmentDirectory("UV_CACHE_DIR", requiring: "uv", fallback: context.home(".cache/uv"))]
            }
        ),
        TargetDefinition(
            id: "poetry-cache",
            name: "Poetry cache",
            note: "Poetry downloads packages again as needed.",
            category: .python,
            activity: .downloaded,
            source: .paths { [$0.caches.appendingPathComponent("pypoetry")] }
        ),
        TargetDefinition(
            id: "conda-pkgs-cache",
            name: "Conda package cache",
            note: "Only the shared package cache. Your environments are not touched.",
            category: .python,
            activity: .downloaded,
            source: .paths { context in
                context.firstExisting(
                    ["miniconda3", "miniconda", "anaconda3", "miniforge3", "mambaforge"]
                        .map { context.home("\($0)/pkgs") }
                )
            }
        )
    ]

    static let buildTools: [TargetDefinition] = [
        TargetDefinition(
            id: "cargo-registry",
            name: "Cargo registry cache",
            note: "Cargo downloads crate sources and index data again as needed.",
            category: .buildTools,
            activity: .downloaded,
            source: .paths { [$0.home(".cargo/registry")] }
        ),
        TargetDefinition(
            id: "rustup-downloads-cache",
            name: "rustup download cache",
            note: "Only staged downloads. Installed toolchains are left alone.",
            category: .buildTools,
            activity: .downloaded,
            source: .paths { [$0.home(".rustup/downloads")] }
        ),
        TargetDefinition(
            id: "go-mod-cache",
            name: "Go module cache",
            note: "Go downloads modules again on the next build.",
            category: .buildTools,
            activity: .downloaded,
            source: .paths { context in
                context.toolDirectory("go", ["env", "GOMODCACHE"], requiring: "mod").map { [$0] }
                    ?? [context.home("go/pkg/mod")]
            }
        ),
        TargetDefinition(
            id: "go-build-cache",
            name: "Go build cache",
            note: "Go rebuilds cached packages on the next build.",
            category: .buildTools,
            activity: .built,
            source: .paths { context in
                context.toolDirectory("go", ["env", "GOCACHE"], requiring: "go-build").map { [$0] }
                    ?? [context.caches.appendingPathComponent("go-build")]
            }
        ),
        TargetDefinition(
            id: "bazel-repo-cache",
            name: "Bazel repository cache",
            note: "Bazel downloads external dependencies again. Build output is not touched.",
            category: .buildTools,
            activity: .downloaded,
            source: .paths { [$0.caches.appendingPathComponent("bazel")] }
        ),
        TargetDefinition(
            id: "bazelisk-cache",
            name: "Bazelisk cache",
            note: "Bazelisk downloads the pinned Bazel releases again as needed.",
            category: .buildTools,
            activity: .downloaded,
            source: .paths { context in
                [context.environmentDirectory(
                    "BAZELISK_HOME",
                    requiring: "bazelisk",
                    fallback: context.caches.appendingPathComponent("bazelisk")
                )]
            }
        ),
        TargetDefinition(
            id: "nix-eval-cache",
            name: "Nix evaluation cache",
            note: "Only the evaluation and fetch cache. The Nix store itself is not touched.",
            category: .buildTools,
            source: .paths { [$0.caches.appendingPathComponent("nix")] }
        ),
        TargetDefinition(
            id: "composer-cache",
            name: "Composer cache",
            note: "Composer downloads PHP packages again as needed.",
            category: .buildTools,
            activity: .downloaded,
            source: .paths { context in
                context.firstExisting([
                    context.caches.appendingPathComponent("composer"),
                    context.home(".composer/cache")
                ])
            }
        )
    ]
}
