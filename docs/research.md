# Mac cleaner / uninstaller — market & technical research

*Researched 18 Dec 2026. Star counts, release dates and Homebrew install counts pulled live from the
GitHub and Homebrew APIs on that date; everything else is cited inline.*

## TL;DR

1. **The generic "CleanMyMac alternative" lane is already taken in 2026.** `PureMac` (MIT, SwiftUI,
   notarized, actively maintained, 8.6k★) executed that play. `Mole` (78k★ CLI) dominates the
   terminal. A dozen new SwiftUI cleaner clones launched in Nov–Dec 2026 alone, all under 300★.
   Launching "another free cleaner suite" would be swimming in red water.
2. **There is one real vacuum: the *uninstaller*.** The 15.3k★ leader `Pearcleaner` has been
   **on hold since May 2026** (last release 5.4.3, 26 Nov 2025), has open macOS 27 compatibility
   issues and some nasty safety bugs (`list-orphaned` flagging installed apps' files as orphaned,
   uninstalling one app trashing unrelated prefs). `AppCleaner` is freeware but minimal
   (drag-and-drop one app at a time). `Mole`'s GUI is paid. A wave of paid indie uninstallers is
   rushing in (Doff $12.99, Strata $19.99, Crumb, Purge, Broomkit, SwoopByte…) — demand is
   validated, but **nobody free-and-open is holding the lane**.
3. **The winning wedge is trust, not features.** The category's problem is fear: an uninstaller
   asks for Full Disk Access and then deletes things. Nobody offers *undo* (Put Back), per-file
   confidence grading, and honest "never touch" rules in a free OSS app. That is the product.
4. **macOS 27 ("Golden Gate") adds a fresh pain point**: "System Data" bloat (Apple Intelligence
   on-device models ~17–22 GB, off-switch removed) and a new Privacy → Files & Folders consent
   layer for "other app data". Cleaners are being searched for *because* of this.

---

## 1. Paid market (what people pay, 2026)

| Product | Price | Notes |
|---|---|---|
| **CleanMyMac** (MacPaw) | $39.95/yr (1 Mac), $63.95/yr (2), $127.95/yr (5); monthly ~$9.95–14.95; "lifetime" ~$89.99–119.95 covering only the current major | The default. Suite of 11+ tools, ~200 MB install. Recurring complaints: renewal price hikes, auto-charges, "deleted important stuff", telemetry opt-out. Still millions of users. |
| **App Cleaner & Uninstaller** (Nektony) | $14.95/yr or $34.95 one-time (pricing pages vary: $11.95/mo, $24.95/yr list) | 10M+ users, v10.0.4 (Dec 2026), 20,000-app database, startup items, extensions, updater. Not on the Mac App Store. |
| **Cleaner One Pro** (Trend Micro) | $24.99/yr (often $19.99) | Mac App Store, duplicates, similar-photos. |
| **CCleaner for Mac** | free / $29.95/yr Pro | Duplicates, browser cleaner, uninstaller. |
| **TrashMe 3** | $16.99 one-time | Modern UI, uninstaller-first. |
| **DaisyDisk** | $9.99 | Disk-map only (the "where did it go" job). |
| **OnyX / GrandPerspective** | free | Maintenance / disk-map freeware. |

**2026 indie wave** (all uninstaller/cleaner, all launched after Pearcleaner paused): Doff ($12.99
one-time, macOS 15+), Strata ($19.99 once), Crumb, Purge Uninstaller (free scan, paid Pro),
Broomkit ($34.95/yr or $89.95 lifetime), DataSweeper ($9.99), DiskCleaner, SwoopByte (waitlist),
UninstallGuard. Most are closed-source. Signal: the paid lane is real **and** crowded; the free+OSS
lane is where somebody breaks out.

## 2. Free / open-source landscape (GitHub API, 18 Dec 2026)

| Project | ★ | Lang | License | Last push / release | Brew installs 30d / 365d | State |
|---|---:|---|---|---|---|---|
| **tw93/Mole** | 78,419 | Shell (CLI) | GPL-3.0 | pushed 2026-12-18; V1.77.0 (2026-12-12) | 57,958 / 447,266 | Thriving CLI. **GUI app is paid** ($19 one-time, 2 Macs, closed source). |
| **momenbasel/PureMac** | 8,605 | Swift/SwiftUI | MIT | pushed 2026-12-18; v3.4.0 (2026-11-28) | 4,757 / 21,964 | The open-source CleanMyMac alternative — active, notarized, CLI included, 7-language docs. **The incumbent to respect.** |
| **alienator88/Pearcleaner** | 15,324 | Swift/SwiftUI | Apache 2.0 + Commons Clause (not OSI) | pushed 2026-06-22; **last release 5.4.3 (2025-11-26)** | 1,838 / 40,001 | **On hold since May 2026** (dev lost Mac access). Open bugs incl. macOS 27 breakage and unsafe orphan matching. |
| **AppCleaner** (FreeMacSoft) | — | closed freeware | — | v3.7 (22 Sep 2026) added macOS 27 support + Full Disk Access prompt | 3,953 / 50,102 | Free baseline. Drag-and-drop, one app at a time, no orphan scan, no disk map. |
| **iliyami/MacSai** | 2,301 | Swift | open source | 2026-12-14 | — | Cleaner + optimizer + malware scanner, notarized. |
| **Tencent/lemon-cleaner** | 6,389 | Obj-C | NOASSERTION | 2026-11-19 | — | Big corporate OSS (Chinese). |
| **harry0703/MangoDisk** | 7,302 | Rust | GPL-3.0 | 2026-12-13 | — | Cross-platform disk cleaner/analyzer, safety-first. |
| **Kevin-De-Koninck/Clean-Me** | 1,842 | Swift | MIT | dead since 2021 | — | Historical. |
| **vorssaint/vorssaint-utils** | 39,180 | Swift | — | 2026-12-18 | — | Menu bar toolkit (cleaning among 30 tools). |
| Small 2026 clones | 2–550 | mostly Swift | MIT/GPL | Nov–Dec 2026 | — | ~25+ repos: MacSift, machkit, MacOSCleaner, macsweep, MyMole, Sweep (Lunarion31, 413★), Mop Up, Mole-GUI (122★), CleanMate, LittleClean, … The category is flooded at the bottom. |

Name collisions (already used by Mac cleaners): **Sweep, Broom, Dustpan, Prune, Peel, Crumb,
Purge, Sift, Tidy**. Free on GitHub: **Banish**, Vamoose, Evict, Castaway.

## 3. What users actually complain about

- **"The uninstall story on Mac was always baffling"** — drag-to-Trash leaves caches, prefs,
  containers, launch agents (HN, 2026; recurring since 2015).
- **Subscription fatigue and billing surprises** — Capterra/CleanMyMac reviews: renewal price
  higher than intro, surprise charges, refund trouble. "No subscription" is now a selling point
  used by nearly every new indie cleaner.
- **Fear of over-deletion** — "it throws caution to the wind and deletes important stuff too" is a
  recurring CleanMyMac review theme; the common advice is "review what it flags before deleting".
- **Fake urgency / malware vibes** — the cleaner category has a reputation problem; honest,
  neutral presentation is now a differentiator (PureMac's "no fake urgency" promise).
- **Missing Full Disk Access silently breaks scans** — "without it some files may fail"; tools
  that don't surface FDA status give "misleadingly clean" reports. / "Permission errors usually
  mean Terminal lacks FDA, not that the folder is empty."
- **Maximizing leftovers is the wrong goal** — "more candidates often means worse attribution"
  (Mole's blog). Users want *correct* attribution with confidence signals.
- **macOS 27**: "System Data" bloat (AI models 17–22 GB, no off switch) is the #1 storage search
  in late 2026; new Files & Folders "other app data" consent; Rosetta deprecation ("last version
  with full Rosetta") creates an "which apps are still Intel?" question.
- **Batch uninstalls** — AppCleaner only removes one app at a time.
- **macOS's own uninstall** (System Settings → Storage → Applications) shows sizes and last-used
  dates but still leaves all Library leftovers.

## 4. Where a new product can win (ranked)

1. **The free, open, actively maintained uninstaller with Undo.** Pearcleaner's 40k installs/yr
   have nowhere to go. Match its uninstall scope, add what nobody free offers: an uninstall
   *history* with **Put Back** (restore from Trash to the original path), per-item confidence
   ("high / likely / review"), and reason strings for every candidate.
2. **Safety as the feature, not a disclaimer.** Hard never-touch rules (Apple IDs, Documents,
   share group containers with sibling apps installed, symlink escape checks), preselect only
   High-confidence items, quit-before-uninstall, move *everything* to Trash via
   `FileManager.trashItem` and keep the resulting URLs so it can be undone.
3. **The Trash watcher / sentinel.** When the user drags an app to the Trash themselves (the
   native habit), offer to sweep its leftovers — AppCleaner's SmartDelete and Doff do this;
   Pearcleaner did it with its 2 MB Sentinel. Makes the app feel alive.
4. **Orphan scan** (leftovers of apps deleted long ago) — table stakes in 2026, but Pearcleaner's
   open bugs show how dangerous a sloppy version is. Ship it second, with strict verification.
5. **macOS 27 touch-points**: "Background App Activity" audit (new in 27's Login Items) and an
   "Intel-only apps" list (Rosetta end). Cheap differentiators that get press in late 2026.
6. **Install-receipt aware** (`pkgutil` receipts) — finds files an app's installer dropped outside
   `~/Library`; only DiskSift does this today. Later.

**Do NOT start with** junk/cache cleaning, duplicate finders, malware scans, "speed up your Mac",
or app updates. Those are the red ocean PureMac/Mole/CleanMyMac own, and some (RAM "boosting")
are snake oil.

## 5. Proposed product

- **Name**: Banish (`macforgehq/banish`).
- **One-liner**: *The Mac uninstaller that shows you everything, moves it to the Trash, and lets
  you put it back.*
- **Positioning**: free · open source (MIT) · native SwiftUI · macOS 27 ready · zero telemetry ·
  no subscription. "The successor the 15k★ leader can't ship."
- **v0.1 (MVP)**: app list by size with search → app detail showing the real footprint (bundle +
  Library items + launch agents + logs, grouped, sized, each with a confidence badge and reason)
  → checkboxes (only High preselected; "keep my documents" toggle for user data folders) →
  quit-then-remove → Trash + history → History tab with Put Back; FDA status banner + onboarding.
- **v0.2**: orphan scan; Trash-watcher/sentinel; batch uninstall; launch-agent bootout.
- **v0.3**: install receipts; "Background App Activity" audit; "Intel-only apps" list; Homebrew
  cask detection (`brew uninstall --cask --zap` hand-off); menu-bar mode.
- **Non-goals**: cache/junk cleaning, duplicates, malware, "performance boosting", app updates.

## 6. Technical blueprint

**Discovery**
- Scan `/Applications` and `~/Applications`; `/System/Applications` and `/Applications/Utilities`
  are listed but never offered for removal.
- Read `Contents/Info.plist` directly (CFBundleIdentifier, CFBundleName, CFBundleDisplayName,
  CFBundleExecutable); also enumerate embedded helper bundles
  (`Contents/Library/LoginItems`, `Contents/XPCServices`, nested `*.app`) for extra bundle IDs.
- Icon via `NSWorkspace.shared.icon(forFile:)`; running state via
  `NSWorkspace.shared.runningApplications` matched by bundle identifier.

**Sizes**
- `FileManager.enumerator` summing `totalFileAllocatedSize` (fall back to `fileSize`).
- Note APFS clones/compression make naive sums optimistic — label sizes as approximate.

**Leftover locations (allowlist — nothing outside these is ever a candidate)**
- `~/Library/`: Application Support, Caches, Preferences (+ ByHost), Logs, Containers,
  Group Containers, Saved Application State, HTTPStorages, WebKit, Cookies, Application Scripts,
  LaunchAgents, Services, Application Support/CrashReporter.
- `/Library/`: Application Support, Caches, Preferences, Logs, LaunchAgents, LaunchDaemons,
  PrivilegedHelperTools (system-level removals need admin — v0.2).
- Keychain items and TCC database are **out of scope** (would need special handling).

**Matching & confidence**
- High: exact bundle ID; helper IDs (main ID + suffix / prefix match); exact `group.<id>` /
  `<teamid>.<id>` container names.
- Likely: plain app-name match inside a known Library directory at depth ≤ 2; vendor folder + app
  folder (`Google/Chrome`).
- Review: name without dots in base names only, and never generic words (`App`, `Data`, `Media`).
- Never: `com.apple.*`; anything resolving (after `resolvingSymlinksInPath()`) outside the
  allowlist; a Group Container if another installed app shares that team/group.

**Removal**
- `FileManager.trashItem(at:resultingItemURL:)` — record `{original, trashed, date, size}` in
  `~/Library/Application Support/Banish/history.json`.
- Put Back: move from Trash back only if the original path no longer exists (never overwrite).
- Before removing: quit running app (prompt), `launchctl bootout gui/$UID/<label>` for user
  LaunchAgents before trashing the plist.

**Permissions**
- Needs Full Disk Access to read other apps' containers (`~/Library/Containers/<other app>`).
  Detect by trying to read a protected path; if denied show a clear banner + deep link
  (`x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`) and say which
  results may be incomplete rather than pretending the list is clean.

**Build / distribution**
- Swift package like AutoFrame: `BanishCore` library target (testable against temp-dir fixtures)
  + `Banish` executable target (SwiftUI), packaged into `dist/Banish.app` by a bundle script,
  ad-hoc signed for local use.
- Public downloads: unsigned/ad-hoc apps hit Gatekeeper ("unidentified developer"). Either
  budget for an Apple Developer ID ($99/yr) to notarize, or document the right-click-open /
  `xattr` path. Homebrew cask once there is a notarized release.
- CI on `macos-15-intel` (same runner lesson as AutoFrame: arm64 pool queues).

## 7. Risks

- **Crowded category** — 25+ OSS cleaner clones launched in the last two months; distribution
  (README quality, stars, r/ macapps, HN launch) matters as much as code.
- **Full Disk Access is a big ask** — a brand-new binary requesting FDA will be distrusted.
  Mitigate: tiny codebase, no networking, MIT, "moves to Trash, never deletes", visibly explained
  reasons, undo history.
- **Deleting something important** — the Pearcleaner bug list is a catalogue of how this goes
  wrong. The never-touch list and confidence presets are non-negotiable.
- **Apple tightening privacy** — each macOS release raises the bar for reading other apps' data;
  a cleaner lives on the edge of it.

## 8. Sources

Primary (checked live): GitHub REST API (repo metadata, releases, issues), Homebrew formula/cask
analytics API (`formulae.brew.sh`), `freemacsoft.net/appcleaner`, Pearcleaner/PureMac/Mole READMEs.
Secondary (blogs & review sites, Dec 2026): capterra.com CleanMyMac pricing, nektony.com pricing
and product pages, cleanwithcrumb.com / datasweeper.app / bundl.run / favtray.com / macfolio.com
round-ups, mole.fit blog, qiffe.com / stratamaccleaner.com / uninstallguard.app (Doff/Strata),
hn.algolia.com comments, doyourdata.com macOS 27 "System Data" guide, macbreeze.com on the
Apple Intelligence toggle.
