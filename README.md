# Banish

**The Mac uninstaller that shows you everything, moves it to the Trash, and lets you put it back.**

Free · open source (MIT) · native SwiftUI · zero telemetry · no subscription · macOS 27 ready.

> **Status: research / pre-alpha.** Nothing is built yet — the market and technical brief lives
> in [docs/research.md](docs/research.md).

## Why another Mac cleaner?

Because in 2026 the "cleaner suite" lane is full (PureMac, Mole, CleanMyMac) and the
**uninstaller** lane has a hole: the 15k★ open-source leader Pearcleaner has been on hold since
May 2026, AppCleaner is minimal, and Mole's GUI is paid. Meanwhile paid indie uninstallers keep
appearing because people still ask for the same thing:

> Drag an app to the Trash and its caches, preferences, containers and launch agents stay behind.

Banish is the free, open-source answer, built around the thing the category never gets right:
**trust**.

## What it will do

- **Uninstall apps completely** — the bundle, Application Support, caches, preferences, logs,
  containers, launch agents, saved state — grouped, sized and explained.
- **Reason for everything** — each candidate shows *why* it matched and a confidence level; only
  the certain ones are ticked by default.
- **Undo** — everything goes to the Trash via macOS and is recorded in a history; **Put Back**
  restores an uninstall to where it was.
- **Never touch** — Documents/Desktop/Downloads, `com.apple.*`, shared group containers with a
  sibling app still installed, anything outside the Library allowlist, symlink escapes.
- **Orphan scan** — leftovers of apps you deleted long ago.
- **Trash watcher** — drag an app to the Trash yourself and Banish offers to sweep up after it.

See [docs/research.md](docs/research.md) for the full market data, competitive gap and technical
blueprint (permissions, leftover locations, matching rules, distribution).

## Non-goals

Cache/junk cleaning, duplicate finders, malware scanners, "speed up your Mac" puffs, app updaters.

## License

[MIT](LICENSE)

## Project handbook

[Product overview, architecture, and research](docs/banish-handbook.md)
