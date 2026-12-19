# Banish

**The Mac uninstaller that shows you everything, moves it to the Trash, and lets you put it back.**

Free · open source (MIT) · native SwiftUI · zero telemetry · no subscription.

> **Status: v0.1.0 pre-alpha.** The native app builds, passes its fixture tests, and runs on
> macOS 14+. Removal and Put Back have not yet been exercised against real apps and Trash on a
> disposable account or VM — do that before pointing it at anything you care about.
> Market and technical background lives in [docs/research.md](docs/research.md).

## Why another Mac cleaner?

Because in 2026 the "cleaner suite" lane is full (PureMac, Mole, CleanMyMac) and the
**uninstaller** lane has a hole: the 15k★ open-source leader Pearcleaner has been on hold since
May 2026, AppCleaner is minimal, and Mole's GUI is paid. Meanwhile paid indie uninstallers keep
appearing because people still ask for the same thing:

> Drag an app to the Trash and its caches, preferences, containers and launch agents stay behind.

Banish is the free, open-source answer, built around the thing the category never gets right:
**trust**.

## What v0.1 does

- **Installed application discovery** — `/Applications`, `~/Applications`, `/System/Applications`
  and `/Applications/Utilities`; search by name or bundle ID, sort by size or name. Apple and
  system apps are listed as protected and cannot be selected.
- **Footprint scan per app** — the bundle plus an explicit `~/Library` allowlist: Application
  Support, Caches, Preferences (including ByHost), Logs, Containers, Group Containers, Saved
  Application State, HTTPStorages, WebKit and Launch Agents. Unreadable categories are reported
  as partial coverage, never as empty.
- **Launch agents** — plists in `~/Library/LaunchAgents` that match the app's bundle ID (exact or
  bundle-ID prefix) are offered for manual review. Before moving one, Banish stops it with
  `launchctl bootout gui/$UID/<label>`; it never runs `disable`, never touches `com.apple.*`
  labels and never fails the move if `launchctl` refuses.
- **Storage** — read-mostly disk explorer with size ranking, drill-down, breadcrumb and
  inspector. Sizes are visible anywhere inside the home folder except Documents, Desktop,
  Downloads, Keychains, `.Trash` and system locations; only a single explicit item that sits
  directly in an approved cleanup folder (Caches, Logs, Preferences, Saved Application State,
  Application Support, HTTPStorages, WebKit) can be moved to Trash.
- **Junk Cleanup** — immediate children of `~/Library/Caches` and `~/Library/Logs` only. Nothing
  is preselected, caches/logs of running apps are blocked, `com.apple.*` and Banish's own data
  are skipped, and Downloads is never enumerated.
- **Possible Leftovers** — identifier-shaped items in the `~/Library` allowlist that match no
  installed app. Removal is offered only when Banish's own uninstall history recorded removing
  that exact bundle ID, the installed-app inventory was complete, and the item is inside a
  cleanup root. Unknown identifiers are shown as blocked evidence only; Containers and Group
  Containers are never candidates.
- **Reason for everything** — every candidate shows its path, estimated size, a confidence tag
  and *why* it matched. Only the app bundle and exact bundle-ID caches/logs are ticked by
  default; anything that could hold personal data stays unticked.
- **Trash only** — approved items go through `FileManager.trashItem`; nothing is permanently
  deleted, no `rm`, no privileged helper, no forced quit (Banish asks the app to quit normally).
- **History + Put Back** — every operation is recorded in
  `~/Library/Application Support/Banish/history.json` before anything moves; moved items can be
  put back to their original path while they are still in Trash. Restoration never overwrites an
  existing file.
- **Never touch** — Documents/Desktop/Downloads, `com.apple.*`, shared or unverified containers,
  symlinks, escaped paths and items that changed after scanning are rejected.
- **Honest permissions** — Banish works without Full Disk Access; when access fails it says so
  and offers a deep link to the Full Disk Access pane.

Explicitly outside v0.1: batch uninstall, Trash watcher, vendor-folder detection, privileged
helpers, duplicates, malware scanning, "speed up your Mac", app updaters.

## Build and run

Requirements: macOS 14+, Swift 6 toolchain (Xcode 16+ or the Command Line Tools).

```bash
swift build
swift test
./Scripts/build-app.sh     # tests, release build, icon, dist/Banish.app, ad-hoc signature
open dist/Banish.app
```

Only the Command Line Tools are needed on a Mac without Xcode. Because the `@State` macro's
plugin ships only with full Xcode, the views keep their few bits of local state in a boxed
`ObservableObject` (`LocalState`) instead — see the note in `Sources/Banish/Design.swift`.

## Project layout

```text
Banish/
├── Package.swift
├── Sources/
│   ├── BanishCore/                 # pure logic, fixture-testable, no UI
│   │   ├── Models.swift            # app, candidate, history and error models
│   │   ├── FileSafety.swift        # identity, ancestor, path policy, allowlist
│   │   ├── Discovery.swift         # app inventory, Info.plist metadata, sizes
│   │   ├── Scanner.swift           # matching rules, footprint scan, removal planner
│   │   ├── Cleanup.swift           # CleanupPolicy + Storage/Junk/Orphan scanners
│   │   └── Operations.swift        # Trash + durable history + Put Back coordinator
│   └── Banish/                     # SwiftUI app
│       ├── BanishApp.swift         # window, sidebar, commands
│       ├── AppModel.swift          # @MainActor state and operations
│       ├── Design.swift            # brand, surfaces, tags, loading state
│       ├── ApplicationsView.swift  # app browser
│       ├── ReviewView.swift        # footprint review + confirmation sheet
│       ├── CleanupViews.swift      # Storage, Junk Cleanup, Possible Leftovers
│       └── HistorySettings.swift   # history, Put Back, settings, report
├── Tests/BanishCoreTests/          # Swift Testing fixtures (temp dirs only)
├── Resources/Info.plist
├── Scripts/
│   ├── icon.swift                  # generates the app icon with AppKit
│   └── build-app.sh                # tests → release build → dist/Banish.app
└── .github/workflows/ci.yml
```

## Safety model

- Scanning and review are read-only; nothing moves until an explicit confirmation.
- Ownership confidence and removal eligibility are separate decisions.
- Every uninstaller move goes through `PathPolicy.validate`; every cleanup move (Storage, Junk,
  Leftovers) goes through `CleanupPolicy.validate` right before Trash. Both share `FileSafety`
  identity checks, and a directory cleanup is refused if its subtree contains a symlink, a
  special file or another volume.
- Read authorization and Trash authorization are separate: Storage can measure a folder it is
  not allowed to modify, and the inspector says so.
- No permanent deletion, no silent permission failure, no automatic retries of unresolved
  operations, no telemetry or networking.
- A crash or failure mid-move leaves that item marked **unresolved** in History instead of
  guessing where it went.

Known limits of this pre-alpha (release blockers in the handbook): URL-based Trash has a residual
validation-to-move race, container ownership is blocked rather than verified, helper attribution
is name-based, and real Trash/Put Back behaviour still needs QA on a disposable account or VM.

## License

[MIT](LICENSE)
