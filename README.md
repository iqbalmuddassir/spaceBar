# SpaceBar

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

SpaceBar is an open source macOS menu bar app for reclaiming disk space without digging through Finder.

Developer machines fill up with regenerable junk: Xcode DerivedData, package caches, simulators, Docker build cache, temp files, and piles of screenshots. SpaceBar makes that reclaimable space visible and removable from one panel.

<p align="center">
  <img src="Docs/spacebar-panel.png" alt="SpaceBar panel showing free space, reclaimable caches, and cleanup actions" width="420" />
</p>

## What is SpaceBar

- Shows free disk space in the menu bar as a colored pill (green, orange or red; thresholds are configurable)
- Scans known cache and cleanup locations and groups them by what happens when you clean them:
  - **Rebuilds itself**: caches your tools recreate on their own
  - **Goes to the Trash**: your own files, such as archives, emulators and device backups. You can put them back
  - **Permanent**: Docker images and volumes, Time Machine local snapshots, emptying the Trash. Never ticked for you
- Tells you how long ago each item was last touched, such as "Built 20 minutes ago" or "Downloaded 40 days ago"
- Ticks only old caches, and says why anything was held back
- Cleans everything you ticked in one press, after a confirmation that shows what happens to each item
- Warns you when the app that owns a cache, such as Xcode, is still open
- Keeps a local history of every clean, with Put back for anything moved to the Trash
- Lets you review screenshots and recordings, downloaded installers (`.dmg`, `.pkg`, `.iso`) and project build folders (`node_modules`, `target`, `Pods`, `.venv` and more) file by file. They go to the Trash

Sizes use decimal GB (1 GB = 1,000³ bytes), same as System Settings → Storage.

## How it works

SpaceBar runs only in the menu bar, with no Dock icon. Click the pill to open the panel. It scans cleanup targets under your home folder and the temporary folder, measures each one, and lists only the ones with something to free. Results less than a minute old are reused, so opening the panel again is instant.

Every location comes from one table in `SpaceBar/Core/Targets/TargetCatalog.swift`, and nothing outside it is ever deleted. Before anything is removed, SpaceBar checks that the file is still the same one it scanned, so a folder swapped for a link after the scan is left alone. Command-line tools such as `docker` and `xcrun` run from fixed system paths with a time limit.

Project build folders are found by walking your home directory (skipping `Library`, `Pictures`, `Movies`, `Music`, `Applications`) and matching regenerable folder names against the project file that proves a tool owns them, such as `node_modules` next to `package.json`, `target` next to `Cargo.toml`, `.venv` containing `pyvenv.cfg`. Nothing is ticked for you, and each folder goes to the Trash.

Some cleanups need Full Disk Access; emptying Trash needs Automation access to Finder. When either is missing, SpaceBar shows a guided overlay with a link to System Settings.

Free space in the menu bar reflects the **startup disk** only.

Build and run from source (see below). Unsigned local builds are for contributors until a notarized or Homebrew distribution exists. Release engineering steps live in [Docs/DISTRIBUTION.md](Docs/DISTRIBUTION.md).

Screenshots & recordings are matched by English-style filenames (`Screenshot…`, `Screen Recording…`). Localized capture names may be missed.

## How to use

1. Launch SpaceBar. The free-space pill appears in the menu bar.
2. Click the pill to open the panel and wait for the first scan.
3. Read the headline: how much you can recover, and what it costs.
4. Adjust the ticks. Items touched recently are left off on purpose.
5. Press **Clean**, check what happens to each item, and confirm.
6. Use **Put back** on the result screen or in History if you change your mind about anything that went to the Trash.

### Build from source

```bash
cd ~/Projects/SpaceBar
xcodegen generate
xcodebuild -scheme SpaceBar -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/SpaceBar.app
```

Or open `SpaceBar.xcodeproj` in Xcode and run.

Requires macOS 26 or later and Xcode 26 or later; [XcodeGen](https://github.com/yonaskolb/XcodeGen) to generate the project. Built with Swift, SwiftUI and AppKit, with no third-party dependencies.

## How to contribute

Contributions are welcome: bug reports, feature ideas, and pull requests alike.

1. Fork the repo and create a branch off `main`.
2. Make your change, following the build steps above.
3. Run formatting, linting, and tests before opening a PR:

   ```bash
   swiftformat SpaceBar SpaceBarTests --config .swiftformat
   swiftlint lint --config .swiftlint.yml --strict SpaceBar SpaceBarTests
   xcodebuild -scheme SpaceBar -destination 'platform=macOS,arch=arm64' -derivedDataPath build test
   ```

4. Open a PR describing what changed and why.

Unit tests cover the delete guard, target discovery, cleaning and selection logic, history and the menu bar pill. The models take a `CleanupEngine`, so tests use a fake engine and never touch real caches.

Found a bug or have an idea? Open an issue.

## Copyright

Copyright © 2026 Muddassir Iqbal. Licensed under the [MIT License](LICENSE).
