# Banish: a Mac app uninstaller you can undo

Banish is a free, open-source uninstaller for macOS. Pick an app, see every file it found and why,
move the ticked ones to the Trash, and put them back if you change your mind.

SwiftUI, macOS 14 or later, MIT licence. No accounts, no tracking, no network access, no permanent deletion.

> **Status: pre-release.** Matching, removal and Put Back are tested against fake apps, a fake
> Library and a fake Trash. They have not yet been exercised on real apps and the real Trash, so
> keep a backup and read the list before you confirm.

![Reviewing an app's files before removing it](docs/images/review-light.png)

## What it does

- **Lists your apps** with size and last use. Sort by size, longest unused or name; search by name
  or bundle ID. Apps that are part of macOS are hidden.
- **Shows exactly what goes** and how much space it takes: the app, its caches, logs, preferences,
  containers, Application Support folder, saved state, web data and background (launch) items.
- **Ticks only what is certain**: the app, caches, logs and saved state named exactly for its
  bundle identifier, and launch agents that start a program inside it. Anything that may hold your
  data waits for you to tick it.
- **Keeps what is shared**: files of other installed apps, shared group containers, and data still
  used by a second copy of the app stay put, with the reason shown.
- **Tells you what it cannot do**: system extensions, a vendor's own uninstaller, package receipts
  and items in `/Library` that need an administrator are listed as notes and left alone.
- **Finds leftovers** of apps that are already gone. Nothing there is ticked for you.
- **Undoes**: everything goes to the Trash and is written to a history file first. Put it back
  (⌘Z, or per item) even after relaunching, as long as the Trash has not been emptied.

![Leftovers of an app that is gone](docs/images/leftovers-light.png)
![After removal, with Put Back](docs/images/removed-light.png)

The pictures are drawn offscreen from made-up apps.

## Install

Download `Banish-<version>.zip` from [Releases](https://github.com/macforgehq/banish/releases),
if one is published, unzip it and move Banish to Applications. It is ad-hoc signed and **not
notarized**, so on first launch macOS will refuse; open System Settings › Privacy & Security and
choose **Open Anyway**. Compare the download with the `.sha256` file next to it.

Banish works without Full Disk Access. With it, macOS lets Banish read more app data (such as
sandbox containers) and the Trash. Settings (⌘,) has a button to the right pane.

## Keyboard

⌘O open an app · ⌘F search · ⌘1/2/3 Apps, Leftovers, History · ⌘⌫ move to Trash ·
⌘Z put back · ⌘R refresh

## Limits

- It only removes apps in `/Applications` and `~/Applications` (including one folder deep).
- Matching is by bundle identifier or exact name, so it can miss oddly named files.
- It cannot remove anything that needs an administrator password.
- Between the last check and the move to the Trash there is a very small window in which another
  program could change a file; Banish does not lock files.

## Build from source

Needs a Swift 6 toolchain (Xcode 16+ or the Command Line Tools).

```bash
swift test
./Scripts/build-app.sh                 # tests, release build, icon, dist/Banish.app
BANISH_RENDER=docs/images swift run Banish   # redraw the screenshots from fake apps
```

`Sources/BanishCore` holds matching, scanning, removal and history, with no UI; `Sources/Banish`
is the app. Background research is in [docs/research.md](docs/research.md).

Pushing a tag like `v0.2.0` builds a universal app and publishes it with a checksum. A tag with a
suffix (`v0.2.0-beta.1`) is published as a pre-release.

## License

[MIT](LICENSE)
