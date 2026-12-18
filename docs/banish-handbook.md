# Banish — Product, Architecture, and Research Handbook

Start with the product overview for Banish requirements. The market brief and CleanMyMac material explain the research behind those decisions; their alternate roadmaps are not implementation requirements.

- [Product overview](#product-overview)
- [Market and technical research](#market-and-technical-research)
- [CleanMyMac competitive deep dive](#cleanmymac-competitive-deep-dive)
- [Supplemental cleaner PRD](#supplemental-cleaner-prd)

---

## Product overview

**Banish is a free, open-source native Mac uninstaller that shows what belongs to an app, moves approved items to the Trash, and lets you put them back.**

**Status:** Research / pre-alpha. This document describes the proposed product and release criteria, not shipped functionality. macOS 27 readiness is a target to verify, not a compatibility claim.

## 1. The problem and the opportunity

Dragging an app to the Trash removes its bundle, but can leave preferences, caches, logs, and support files behind. Finding those files manually is tedious, and similar names or shared folders can make ownership ambiguous. A cleanup tool that guesses incorrectly can cost the user more than the space it saves.

Banish is for people removing unused apps, reclaiming app-related space, or replacing the guesswork of manual cleanup. Its advantage is not the longest list of files or the largest space-saved number. It is a reviewable process: **show the evidence, ask before acting, and preserve a way back.** Banish is MIT-licensed, has no subscription or telemetry, and operates locally without an account.

CleanMyMac is a design reference, not the scope: borrow its scan-then-review workflow, clear categories, and activity history. Do not borrow its all-in-one maintenance model or health scores.

## 2. What the first release does

| Screen | What the user can do | What Banish must communicate |
| --- | --- | --- |
| Applications | Search and sort installed apps, select one, and scan its footprint. | Approximate sizes, running state, and any scan limits. Protected apps are not removable. |
| Review | Inspect the app bundle and proposed leftovers by category, with path, size, match reason, and confidence. Change the selection. | Only high-confidence, low-risk items are preselected. Potential user data is unchecked by default, even when ownership is clear. |
| Confirm and move | Review the exact selection, quit the app if needed, and confirm **Move to Trash**. | No files move during scanning. Changed, blocked, and failed items are reported individually; nothing is force-deleted. |
| History | See what moved, what failed, and choose **Put Back** for an earlier operation. | Restore can fail if Trash was emptied, a volume is unavailable, or an original path is occupied. Banish never overwrites. |
| Access and settings | Check scan coverage and optionally open Full Disk Access settings. | Access is optional for basic use. A partial scan is not proof that there are no leftovers. |

**Example:** A user picks an old editor. Banish proposes its bundle and a cache whose filename matches the bundle ID. It shows a matching Application Support folder separately because it might hold presets or other user data. The user leaves that folder unchecked, confirms the other two items, and can later restore either item from History if it is still in Trash.

**Outside v0.1:** Orphan scans, batch uninstall, background monitoring, privileged helpers, automated service unloading, and system-level file removal.

**Outside the product:** General junk cleaning, duplicate detection, malware scanning, RAM or performance boosts, updating other apps, cloud cleanup, and secure erase. Removing a cache specifically attributed to an app during uninstall is not general cache cleaning.

## 3. How Banish works

### Discover and classify

- Discover bundles in `/Applications` and `~/Applications`; represent protected locations such as `/System/Applications` and `/Applications/Utilities` as non-removable. Read `Contents/Info.plist` for identity and inspect embedded helpers for corroborated identifiers. Use `NSWorkspace` for icons and running-state discovery.
- Scan an explicit per-user `~/Library` allowlist: Application Support, Caches, Preferences (including ByHost), Logs, Containers, Group Containers, Saved Application State, and other narrowly defined roots in the [technical research](#6-technical-blueprint). The allowlist controls where to look, not what to remove. Do not traverse arbitrary home directories or recurse into vendor folders looking for a name match without a depth limit.
- Separate **ownership confidence** from **removal eligibility**. Exact bundle-ID matches can be high confidence; app-name or vendor/name matches require review. Shared or unverified containers are blocked. An exact match never overrides a protection rule, and suffix similarity alone is not proof of ownership.
- Prefer allocated size, with logical size as a fallback. Label estimates clearly: APFS clones, compression, and moving files to Trash mean the selected footprint is not the same as space immediately reclaimed.

### Plan, move, and restore

1. Build a read-only candidate list. Each candidate carries a URL, category, evidence, estimated size, and eligibility; keep permission errors distinct from empty results.
2. Build a removal plan from the user's selection. Remove overlapping parent/child operations. Prompt for a normal quit when needed; if the app or a known helper is still active, defer affected items rather than force-killing it.
3. Immediately before each move, verify that the item is still the reviewed item and still inside an authorized root. Reject symlinked candidates, escaped paths, and changed identities; fail closed if validation is inconclusive. Apply the same root and ancestor checks when restoring.
4. Use `FileManager.trashItem(at:resultingItemURL:)`, not `rm` or permanent deletion. Record a pending operation before moving and persist the returned Trash URL and per-item outcome as work completes. A crash between a move and recording its result may leave an unresolved item: surface that state rather than guessing a Trash path or retrying automatically.
5. **Put Back** restores the recorded item only when it is still identifiable and the original path is safe and vacant. Report partial restores and retain unresolved entries. Do not promise a transactional uninstall, unlimited recovery, or restoration of runtime state.

## 4. Trust, permissions, and safety

- Never target OS-managed locations, Apple system apps or `com.apple.*` data, Keychain, privacy databases, personal folders such as Documents/Desktop/Downloads, cloud storage, or anything outside approved roots. Do not modify the contents of signed bundles; the app bundle is moved as a unit.
- Never remove a group container when another installed app uses it or ownership cannot be established. Protect Banish's own records. Scan and review operations must not modify files.
- Ship the first version as an ordinary user process, without root, `sudo`, or a privileged daemon. Respect SIP and macOS privacy controls. Full Disk Access can expand scan coverage, but does not grant administrator rights or make protected data eligible for removal.
- Store operation history locally under `~/Library/Application Support/Banish`. Paths can be sensitive; do not upload history or place full paths in routine diagnostic logs. No telemetry or background network scanning.
- Prefer direct distribution for cross-app access. Use an ad-hoc signed bundle for local development; target Developer ID signing and notarization for public builds. Treat Mac App Store distribution and sandbox-related scope changes as a separate decision.

## 5. Proposed implementation

| Layer | Responsibilities |
| --- | --- |
| `BanishCore` | App inventory, leftover scanner, match rules, path policy, removal planner, Trash/restore coordinator, and local history. Inject filesystem and Trash operations so tests can run against fixtures. |
| `Banish` app | SwiftUI navigation and review, AppKit/`NSWorkspace` integration, confirmation, permissions guidance, and history. Run scans off the main actor, publish progress, and allow cancellation before confirmation. |
| Build and QA | Swift Package Manager targets and a bundle packaging script. Run fixture tests on macOS CI; use a disposable macOS account or VM for real Trash, permissions, and restore checks. Verify supported system versions and architectures before publishing them. |

This is a proposed architecture, not a claim about files already in the repository. Keep destructive behavior behind the same policy layer regardless of which screen initiates it.

## 6. Roadmap and release gates

- **v0.1 — Trustworthy uninstall:** Read-only discovery and review first; then Trash execution, durable history, and Put Back. Add permission messaging, packaging, and manual macOS QA before public distribution.
- **v0.2 — Broader uninstall workflows:** Consider strict orphan detection, batch review, and an opt-in Trash watcher. Orphan candidates need positive attribution; failure to find an installed app is not sufficient. A watcher should offer review, not remove files automatically.
- **Later — Evaluate, do not promise:** App reset, receipt attribution, Homebrew hand-off, background-item audit, and a read-only app footprint visualization. Consider these only if they improve the uninstall workflow without weakening review or restore guarantees.

### MVP acceptance checklist

- An app with known leftovers can be discovered, reviewed, moved to Trash, and restored to its original paths. Unselected files remain unchanged.
- Ambiguous matches and potential user data are not preselected. Shared containers, protected paths, symlink escapes, and candidates replaced after scanning are not moved.
- Without Full Disk Access, the app remains usable and labels incomplete results. A busy app, permission denial, or partial file move yields a specific, actionable result.
- History survives relaunch. Restore neither overwrites an existing path nor claims success for missing Trash items. Interrupted operations are shown as unresolved when their outcome is unknown.
- Fixture tests cover matching and path policy, eligibility, operation failures, overlapping candidates, and restore collisions. Real macOS QA confirms that Trash and Put Back work under actual permissions and filesystem behavior.

**How to judge the MVP:** Prioritize correct defaults and successful restores over scan breadth or reported bytes. Measure with curated fixtures, manual testing, and opt-in bug reports, not telemetry.

## 7. Project references

- [README](../README.md): public pitch, status, and non-goals.
- [Market and technical research](#market-and-technical-research): competitive landscape, path inventory, and implementation options.
- [CleanMyMac deep dive](#cleanmymac-competitive-deep-dive): competitive reference and candidate ideas, not requirements for Banish.
- [MIT License](../LICENSE).

---

## Market and technical research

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

- **Name**: Banish (`Sollama123/banish`).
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

---

## CleanMyMac competitive deep dive

> **REFERENCE ONLY — Competitive intelligence for Banish. Not a pivot.**
>
> *Researched 18 Dec 2026. Product facts cross-checked against MacPaw's own support
> knowledgebase, store pages, and independent 2026 reviews (see §8 Sources).
> macOS paths/commands verified against Apple docs and current macOS 26/27 behaviour.*
>
> **How this file relates to the rest of the repo (read this first):**
>
> | File | Owner | Status |
> |---|---|---|
> | [`docs/research.md`](#market-and-technical-research) | Market + Banish product brief (existing) | **Untouched by this doc.** Still the source of truth for *what Banish is*. |
> | [`README.md`](../README.md) | Banish positioning | **Untouched.** Non-goals there still stand. |
> | `docs/cleanmymac-deep-dive.md` (this file) | Research agent | **New file only.** No code, no Xcode project, no `Package.swift`, no `Sources/` — so the building agent can work in parallel with zero merge conflicts. |
>
> **If you are the building agent:** do not implement modules marked `❌ OUT OF SCOPE
> for Banish` in Appendix A. This document describes CleanMyMac so you can
> *understand* the category, steal the *patterns* (confidence grading, Trash+Undo,
> FDA onboarding, Space Lens scanning), and explicitly *not* rebuild the red ocean
> (junk cleaning, duplicates, malware, "speed up your Mac", updaters) that
> [`research.md` §4–5](#market-and-technical-research) already rejected. See Appendix B for file
> ownership / coordination rules.
>
> **If you are a future agent building a generic cleaner** (not Banish): §§1–6 are
> a standalone PRD. Appendix A tells you which parts to drop if you *are* Banish.

---

## Table of Contents

- [TL;DR — the 10 things that matter](#tldr--the-10-things-that-matter)
- [1. Core Value Proposition & Feature Breakdown](#1-core-value-proposition--feature-breakdown)
- [2. Under-the-Hood macOS Mechanics](#2-under-the-hood-macos-mechanics-the-how-it-works)
- [3. macOS Security, Sandboxing & Permissions](#3-macos-security-sandboxing--permissions-crucial-hurdles)
- [4. Recommended Tech Stack for "Vibe Coding"](#4-recommended-tech-stack-for-vibe-coding)
- [5. UI/UX & Design Philosophy](#5-uiux--design-philosophy)
- [6. Safety Guardrails (Avoiding "Bricking" the User's Mac)](#6-safety-guardrails-avoiding-bricking-the-users-mac)
- [Appendix A. Banish Relevance Map](#appendix-a-banish-relevance-map--adopt--adapt--reject)
- [Appendix B. Coordination — How Not to Conflict With the Building Agent](#appendix-b-coordination--how-not-to-conflict-with-the-building-agent)
- [Appendix C. Quick-Reference Checklists for an AI Coding Agent](#appendix-c-quick-reference-checklists-for-an-ai-coding-agent)
- [8. Sources](#8-sources)

---

## TL;DR — the 10 things that matter

1. **CleanMyMac is a suite, not a tool.** 8 sidebar modules (Smart Care, Cleanup,
   Protection, Performance, Applications, My Clutter, Space Lens, Cloud Cleanup)
   + a Menu Bar Assistant + My Tools/My Activity. The *front door* is Smart Care:
   one scan that chains 5 checks and presents one results screen.
2. **Users pay for aggregation + confidence, not magic.** macOS already has
   System Settings → Storage, Activity Monitor, Login Items, and XProtect.
   CleanMyMac wins by putting them in one window, auto-selecting "safe" items,
   and speaking in plain English ("11.3 GB of junk") instead of paths.
3. **The App Store edition is a different product.** Apple sandboxing strips
   system caches/logs, language files, universal binaries, broken login items,
   iOS backups, deleted-user data, and *all* Maintenance Tasks (DNS flush,
   purgeable space, Spotlight reindex, disk-permission repair, RAM freeing,
   periodic scripts, Mail speedup, Time Machine thinning). Direct DMG
   (MacPaw Store / Setapp) is the full product. This is the single most
   important architectural fact in this doc — see §3.2 matrix.
4. **Everything deletable is regenerable or Trash-recoverable.** CleanMyMac's
   safety story is "Safety Database" + review-before-delete + Trash (not
   permanent delete), except Performance maintenance tasks and the Shredder,
   which do not reverse. Banish's wedge is to make Undo *first-class* (Put Back).
5. **Malware is the weakest module.** Moonlock Engine is an on-demand signature
   scanner (no real-time, no scheduled scans, no AV-TEST/AV-Comparatives
   certification; independent testers report EICAR misses). It does not replace
   XProtect. Do not build a malware scanner for Banish — see Appendix A.
6. **"Free up RAM" is snake oil.** macOS manages memory; freeing RAM just
   forces re-loading and can slow the machine. CleanMyMac still ships it
   (direct edition only). A trust-first product should *not* ship it, or should
   label it honestly as "quit heavy apps".
7. **Space Lens is a parallel filesystem walk + squarified treemap.** The fast
   way is `getattrlistbulk(2)` + work-stealing thread pool + hard-link dedup +
   no symlink/volume crossing, streamed to the UI throttled (~50 ms), rendered
   with SwiftUI `Canvas`. DaisyDisk-style sunburst is the same tree, different
   layout. See §2.4 for the full pipeline.
8. **Privileged work needs a helper, and the helper needs notarization.**
   `SMJobBless` is deprecated (macOS 13+); use `SMAppService` (daemon/agent).
   Sandboxed daemons (macOS 14.2+) need entitlements for `/Library` writes.
   Ad-hoc signing is enough to *run* locally, never enough to *bless* a helper.
9. **Full Disk Access is the make-or-break permission.** Without FDA, scans
   silently under-report (other apps' containers are unreadable). The UX must
   detect denial, say *which* results are incomplete, and deep-link to
   System Settings — never pretend the list is clean.
10. **For Banish, steal the patterns, reject the scope.** Adopt: Uninstaller
    matching + confidence, Trash+history+Put Back, FDA banner, Space Lens
    scanning, Menu Bar *storage* monitor, Trash watcher. Adapt: Background
    Items audit. Reject: junk cleaning, duplicates, malware, RAM boosting,
    updaters, cloud cleanup. Full map in Appendix A.

---

## 1. Core Value Proposition & Feature Breakdown

### 1.1 What is CleanMyMac?

- **Maker:** MacPaw (Kyiv, Ukraine; also Setapp, ClearVPN, Gemini 2, Moonlock).
- **Lineage:** CleanMyMac X (v4.x, macOS 10.13+) → renamed **CleanMyMac 5**
  (Oct 2024, macOS 11+). CleanMyMac X is frozen at macOS Tahoe 26 support;
  all new features land in CleanMyMac 5 (latest 5.7.6, 10 Dec 2026 at research
  date). Universal binary (Apple Silicon + Intel), ~200–320 MB install,
  1200×800 minimum display.
- **Category:** "Mac maintenance suite" — cleanup + protection + performance +
  app management + storage insight in one window. Not a dedicated antivirus,
  not a dedicated uninstaller, not a dedicated disk visualizer — it is the
  *aggregator* of all of those.
- **Distribution (3 editions, different feature sets — see §3.2):**
  1. **MacPaw Store** (direct DMG, Developer ID signed + notarized) — full features.
  2. **Mac App Store** (sandboxed) — reduced features, Apple billing.
  3. **Setapp** (MacPaw's subscription bundle, 260+ apps) — full features,
     billed via Setapp.
- **Malware engine:** **Moonlock Engine** (MacPaw's cybersecurity division,
  introduced in CMM X 4.14.0). Signature-based, on-demand + real-time monitor
  + background scan in the direct edition. Vendor-reported: +49% scan speed
  on Intel, +89% on M-series vs. prior algorithm; AV-TEST quality check
  93.3–99% detection (vendor-reported, no ongoing public certification).
  Independent testers (AllAboutCookies, PCMag) report EICAR test-file misses
  and silent deletion with no user-visible log — treat as "bundled scanner",
  not "antivirus replacement". XProtect Remediator (built into macOS since 12)
  is the free baseline.

### 1.2 Why do users pay over built-in macOS tools?

macOS already ships every *primitive* CleanMyMac uses. The paid value is
**aggregation, automation, and translation**:

| Job | Built-in macOS (free) | CleanMyMac (paid) | Gap the paid app fills |
|---|---|---|---|
| See what's using disk | System Settings → General → Storage (category bars, "Recommendations") | Space Lens treemap + My Clutter (large/old/duplicates/similar images) | Storage gives categories, not *which folder/file*; no drill-down map, no duplicate/similar-image detection |
| Clean caches/logs | Manual `rm -rf ~/Library/Caches/*`, Finder Go-to-Folder | One-click Cleanup with auto-selected "safe" items + review list | Users don't know what's safe; manual deletion breaks signed-in sessions / tokens |
| Uninstall completely | Drag to Trash (leaves Library leftovers) | Applications → Uninstaller (bundle + support + caches + prefs + agents) + File Leftovers | The #1 recurring complaint: "drag-to-Trash leaves everything behind" |
| Update apps | App Store app only; Sparkle apps update themselves | Updater: App Store + Sparkle + custom feeds in one list | No central view of third-party app updates |
| See what's slowing the Mac | Activity Monitor (raw CPU/RAM graphs) | Menu Bar monitors + Performance (Login/Background Items, heavy consumers, hung apps) | Activity Monitor is expert-only; no plain-English "this app is eating CPU" |
| Malware | XProtect / XProtect Remediator (silent, background) | Protection: visible scan, threats list, privacy cleanup, app permissions | XProtect is invisible; users want a *report* and a button |
| Maintenance | Terminal one-liners (see §2.3) | Maintenance Tasks: one-click DNS flush, Spotlight reindex, etc. | Users don't know the commands; `sudo` is scary |
| Cloud storage | Finder/iCloud settings per service | Cloud Cleanup: iCloud + Google Drive + OneDrive + Dropbox in one dashboard | No unified cloud-storage view |

**The honest summary for a builder:** none of the *algorithms* are novel.
The moat is (a) a curated **Safety Database** of "safe to delete" rules built
over years, (b) **UX that auto-selects safe items and explains them in plain
English**, (c) **distribution + brand** (millions of users, Setapp bundle),
and (d) **the Menu Bar Assistant** keeping the app present after the main
window closes. A free OSS product cannot win on (c)/(d) alone — it wins on
**trust** (open code, no telemetry, Trash+Undo, honest copy). That is
Banish's wedge per [`research.md` §4](#market-and-technical-research).

### 1.3 Pricing & editions (Dec 2026, US storefront — verify before quoting)

| Channel | Annual (1 Mac) | Monthly (1 Mac) | One-time (1 Mac) | Trial | Notes |
|---|---|---|---|---|---|
| MacPaw Store | $39.95/yr (promo $27.96) | $9.95/mo (promo $6.96) | $119.95 (promo $83.96) | 7 days, full features | 1/2/5-Mac plans; 30-day money-back; one-time excludes major-version upgrades |
| Mac App Store | ~$39.95/yr equiv. | $15.99/mo (Plus) | One-time unlock (reduced features until unlocked) | 7 days | Sandbox-reduced (see §3.2); Apple refund flow |
| Setapp | Included in Setapp sub | Included | — | 7 days | 1/2/4 Macs; 260+ apps bundle |

Free tier (no purchase): scan-only — you see *how much* junk/clutter was
found, but cleanup/optimization/deletion is gated. This "show the number,
gate the button" pattern is the category standard.

> **Banish note:** Banish is free/MIT/no-subscription. Do not copy the
> paywall pattern. The *scan-then-review* pattern is worth copying; the
> *gate-the-cleanup* pattern is not.

### 1.4 Module-by-module breakdown (CleanMyMac 5.6/5.7 — 8 sidebar modules)

Sidebar order in v5.6: **Smart Care, Cleanup, Protection, Performance,
Applications, My Clutter, Space Lens, Cloud Cleanup** + **My Tools**
(shortcuts page, not a module) + **My Activity** (history). Older CMM X
names (Smart Scan, System Junk, Large & Old Files, Shredder) map to the
new names below.

#### 1.4.1 Smart Care — the front door

- **What:** One-click orchestrator. Runs 5 checks in sequence, then presents
  one results screen with per-module tiles and a single **Run** button.
- **Checks (in order):**
  1. **Cleanup** — System Junk + Mail Attachments + Trash Bins; auto-selects safe items.
  2. **Protection** — Quick malware scan (Moonlock); auto-selects threats.
  3. **Performance** — Suggests periodic maintenance scripts + Flush DNS Cache.
  4. **Applications** — App updates available (excl. system/macOS updates).
  5. **My Clutter** — Duplicate files in Downloads (representative sample;
     full duplicate scan lives in My Clutter).
- **Result tiles:** total GB safely removable · # threats · # maintenance
  tasks · # app updates · # duplicate downloads. User can approve wholesale
  or expand each tile and untick items. **Start Over** rescans.
- **Safety copy:** "CleanMyMac doesn't delete any user files or app data
  unless you choose to. Our Safety Database prevents cleaning errors."
- **Banish relevance:** ✅ *Adapt the pattern* — a single "Scan" that chains
  checks and shows tiles is the best onboarding UX. For Banish v0.1 the
  chain is: *Installed apps → Orphans → FDA status*, not junk/malware.

#### 1.4.2 Cleanup — System Junk, Mail Attachments, Trash Bins

The heart of the product and the reason most people buy it.

| Sub-tool | What it removes | Notes |
|---|---|---|
| **System Junk** | User/system caches, log files, unused language files (`.lproj`), broken login items, broken preferences, deleted-user data, document versions, iOS device backups, universal-binary Intel/ARM slices, Xcode junk | Largest category. Sub-groups have different App Store availability (see §3.2). Auto-selects "safe"; user can dig deeper (downloads, DMGs, file versions). |
| **Mail Attachments** | Local copies of Mail attachments already on the server | Frees space without losing mail. |
| **Trash Bins** | Startup-drive Trash, external-drive Trash, Local Mail Trash | Empties *all* Trash locations, not just the Dock Trash. |

- **Flow:** Scan → grouped results with sizes → checkboxes (safe preselected)
  → **Clean** → items go to Trash (recoverable same-day) → report.
- **Banish relevance:** ❌ *OUT OF SCOPE for Banish* (README non-goal).
  Study the *grouping + size + preselect-safe* pattern only. Do not build
  a junk cleaner — PureMac/Mole already own this lane (see research.md §2).

#### 1.4.3 Protection — Malware Removal, Privacy, App Permissions

| Sub-tool | What it does | Engine / notes |
|---|---|---|
| **Malware Removal** | Signature scan for adware, ransomware, miners, keyloggers; real-time monitor + background scan (direct edition) | Moonlock Engine. Scans: app bundles, launch items, browser extensions, DMGs, archives, mail attachments, USB drives. On-demand in App Store edition; no scheduled scans; no independent lab certification. |
| **Privacy Check** | Clears browser traces (history, cookies, autofill) + recent-item lists | Safari/Chrome/Firefox. Safari + Wi-Fi networks unavailable in App Store edition. |
| **Application Permissions** | Lists apps with camera/mic/files/etc. access; revoke if suspicious | Direct edition only. Revoking a needed permission just re-prompts. |

- **Banish relevance:** ❌ *OUT OF SCOPE.* Malware scanning is a liability
  (false positives, EICAR misses, AV-TEST scrutiny) with no trust upside
  for an uninstaller. If Banish ever shows a "suspicious launch agent",
  link to XProtect / user review — do not ship a scanner.

#### 1.4.4 Performance — Maintenance Tasks, Login Items, Background Items

| Sub-tool | What it does | Direct vs App Store |
|---|---|---|
| **Maintenance Tasks** | Flush DNS Cache · Free Up Purgeable Space · Free Up RAM · Periodic Scripts · Reindex Spotlight · Repair Disk Permissions · Speed Up Mail · Thin Time Machine Snapshots | **Direct only.** All unavailable in App Store edition (sandbox). See §2.3 for exact commands. |
| **Login Items** | Apps that open at login; disable/remove | Both editions. |
| **Background Items** | Daemons/agents running in background ("Allow in the Background"); disable/remove | Both editions. Hooks into macOS Background Task Management (BTM) — "playing by Apple's rules". |
| **Heavy Consumers / Hung Apps** | Top CPU/RAM processes; quit hung apps | Via Menu Bar CPU/Memory monitors + Performance. |

- **Banish relevance:** ⚠️ *Partially adopt.* **Background Items audit**
  is a cheap, high-trust differentiator (research.md §4.5: macOS 27
  "Background App Activity"). **Maintenance Tasks: reject** except
  `launchctl bootout` for an app being uninstalled (already in Banish
  blueprint). **Free Up RAM: reject** (snake oil — see §2.3).

#### 1.4.5 Applications — Uninstaller, Updater, File Leftovers (+ Reset)

The strongest module and the one that competes directly with Banish.

| Sub-tool | What it does |
|---|---|
| **Uninstaller** | Lists installed apps with bundle + support files + caches + prefs + launch agents; removes the whole set in one action. Since Jul 2026 the scan runs in the background so you can review before it finishes. |
| **Updater** | One list of outdated apps: App Store updates + Sparkle updates + custom updates. macOS updates shown but not installable. App Store edition: no App Store/macOS updates. |
| **File Leftovers** | Finds orphaned files from apps deleted long ago (drag-to-Trash residue). |
| **Reset App** (CMM X) | Returns a misbehaving app to first-launch state without touching documents. |
| **Installers / Leftover Files** | Old `.dmg`/`.pkg` installers, leftover files. |

- **Banish relevance:** ✅ *This is Banish's home turf.* Adopt the
  *scope* (bundle + Library + agents) but beat it on **confidence grading,
  reason strings, Trash+Put Back history, and never-touch rules** — the
  things CMM does not offer. See §2.2 for the full path allowlist.

#### 1.4.6 My Clutter — Large & Old Files, Duplicates, Similar Images, Downloads

Replaces CMM X "Large & Old Files". Finds what you forgot:

- **Large & Old Files:** big files not opened in months (size + last-access filters).
- **Duplicates:** same file scattered across drives (size → hash; see §2.5).
- **Similar Images:** near-duplicate photos (burst shots, dumps) via perceptual hashing.
- **Downloads:** old downloads per source (Chrome/Safari/Slack) + duplicate downloads.
- **AI Clutter / AI Junk Files** (newer): Apple Intelligence model caches etc.

- **Banish relevance:** ❌ *OUT OF SCOPE.* Duplicates/similar-images are
  a red ocean and a privacy minefield (reading photo contents). Do not build.

#### 1.4.7 Space Lens — Visual Storage Map

- **What:** Interactive treemap (bubbles/rectangles sized by disk usage) of
  the startup disk or any volume/folder. Click to drill in, inspect, and
  delete directly from the map. Shows hidden files + large folders.
  Rebuilt in v5.1.0. Same scope in all editions (user-level scan, no
  privileged helper needed for the map itself).
- **Banish relevance:** ✅ *Adopt the scanner, adapt the UI.* A Space Lens
  view is the best "where did it go?" answer and a natural v0.3 for Banish
  (research.md §5). The *scan engine* (§2.4) is directly reusable; the
  *delete-from-map* action must go through Banish's Safety Gate + Trash.

#### 1.4.8 Cloud Cleanup — iCloud, Google Drive, OneDrive, Dropbox

- **What:** Connects via OAuth to each cloud service; dashboard of what's
  eating cloud storage (giant videos, old archives, forgotten backups) +
  what's also cached locally. Delete from one place to avoid storage-tier
  upgrade prompts. Newest module; Plus-tier in some packaging.
- **Banish relevance:** ❌ *OUT OF SCOPE.* OAuth + cloud APIs + sync
  conflicts are a different product. Never touch iCloud Drive contents
  from an uninstaller.

#### 1.4.9 Legacy / My Tools extras (for completeness)

| Tool | What | Banish |
|---|---|---|
| **Shredder** | Secure file erasure: *Remove Immediately* (normal delete, incl. locked files) vs *Remove Securely* (overwrite before delete). **Does not reverse.** | ❌ Reject. Permanent overwrite contradicts Trash+Undo trust model. |
| **Screen Cleaning Mode** | Full-screen overlay to wipe screen/keyboard while cleaning | ❌ Reject (gimmick). |
| **Browser Care / Email Cleanup / Time Machine Snapshot** | Browser traces, mail cleanup, snapshot thinning | ❌ Reject. |
| **My Tools** | Shortcut page grouping single-purpose tools (Uninstaller, Downloads, Duplicate Finder, Updater, App Permissions…) with search | ✅ Adapt the *pattern* (searchable tool index) if Banish ever grows beyond uninstaller. |
| **My Activity** | History of actions taken | ✅ Adopt — Banish's History + Put Back is this, done right. |

### 1.5 Menu Bar Assistant ("CleanMyMac Menu") — deep dive

When you close the main window, a lightweight **Menu app** stays resident in
the menu bar (top-right). It is the retention mechanism: the app is always
present, always watching, always nudging. Available even in trial.

#### 1.5.1 Monitors (each is a tile; click for detail view)

| Monitor | Real-time metrics shown | Detail view (on click) | Action from tile |
|---|---|---|---|
| **Health** | Overall score: Excellent → Critical (disk space, threats, battery health, system load) | Breakdown of factors behind the score | Jump to relevant module |
| **Protection** | Protection status (real-time threats, background scan, DB status) | Malware monitor statuses, definitions version | Scan now |
| **Storage** | Free space on startup disk (only the OS partition is monitored) | Disk health %, temperature, data-type breakdown, Trash size, Dropbox free space | **Free Up** (Smart Scan) / empty Trash |
| **Memory (RAM)** | Used vs available; memory pressure | Allocation: macOS vs apps vs available; swap file size; top RAM-consuming apps | **Free Up** (optimize RAM) |
| **Battery** | Charging? % · time remaining | Health % (actual vs designed mAh capacity), temperature, charge cycles | — |
| **CPU (Processor)** | Current load % · temperature | Load graph (real-time), uptime, top 5 CPU-consuming processes | Quit process (1 click) |
| **Network** | Connection status · up/down speeds | Speed test, connection details | — |
| **Connected Devices** | Devices linked via Wi-Fi/Bluetooth/cable (iPhone, iPad, drives, peripherals) | Device list + management | — |

#### 1.5.2 Proactive tips & reminders (the "Assistant" behaviour)

While the Menu is active it surfaces:

- Recommendations for features not yet used.
- **"Completely uninstall this app?"** prompt when you drag an app to Trash
  (the Trash watcher — Banish's planned sentinel, research.md §4.3).
- Weekly cleanup reminders.
- Overfilled Trash / cluttered drive warnings (incl. external drives).
- Low-memory warnings.
- Hung-app detection + one-click quit.

All tips are dismissible (hover 2s → ×) and configurable in
Preferences → Menu / Notifications. App Store edition lacks Protection
Monitor, malware alerts, and some notifications.

#### 1.5.3 How to build it (for a future Banish menu-bar mode)

- **Shell:** SwiftUI `MenuBarExtra` (macOS 13+) with a popover containing
  tiles; or AppKit `NSStatusItem` + `NSPopover` for finer control.
  Keep the Menu app as a *separate lightweight target/process* so closing
  the main window doesn't kill monitoring (CMM does this; a single-process
  `MenuBarExtra` that lives inside the main app also works if the app
  stays resident — simpler, recommended for MVP).
- **Data sources (no privileged helper needed for most):**
  - CPU/RAM/processes: `host_processor_info`, `task_info`, `sysctl`,
    `NSWorkspace.shared.runningApplications` + `ProcessInfo`.
  - Battery: `IOPMAssertion` / `IOService` (`AppleSmartBattery`),
    `ProcessInfo.processInfo.thermalState`.
  - Storage: `FileManager.attributesOfFileSystem(forPath:)` (free/total),
    `IOBSD` / `DiskArbitration` for health/temperature (SMART via
    `IOService` — limited on Apple Silicon; show "Unavailable" honestly).
  - Network: `NWPathMonitor`, `getifaddrs` byte counters (delta = speed).
  - Devices: `IOService` matching for USB/Bluetooth, `NSWorkspace` mounted volumes.
- **Polling:** 1–2 s timer for tiles, 5–10 s for detail graphs. Throttle
  SwiftUI updates; never block the main thread. Use `Timer` + `@Observable`
  state, or `AsyncStream` from a background sampler.
- **Banish relevance:** ⚠️ *v0.3 only* (research.md §5). Ship **Storage +
  Trash watcher** first; CPU/RAM/battery/network are commodity (Activity
  Monitor / iStat Menus already do them) and dilute the uninstaller story.
  If you ship a Menu Bar, ship it for *storage + uninstall prompts*, not
  for "speed up your Mac".

---

## 2. Under-the-Hood macOS Mechanics (The "How It Works")

> **Golden rule for every path below:** measure with `du -sh` / allocated
> size first, quit the owning app before deleting, move to **Trash** (never
> `rm -rf`), and empty Trash only on explicit user confirmation. Space is
> reclaimed when Trash is *emptied*, not when files are moved there.

### 2.1 File System Paths — exact directories scanned for junk

#### 2.1.1 User-level junk (no admin needed; FDA needed for *other* apps' data)

| Category | Exact paths | Regenerates? | Typical size | Notes |
|---|---|---|---|---|
| **User caches** | `~/Library/Caches/` (per-app subfolders, e.g. `com.apple.Safari`, `com.apple.dt.Xcode`, `Google/Chrome/Default/Cache`) | Yes, gradually | 1–20 GB | Quit apps first. Some caches hold session tokens — delete *selectively by subfolder*, never blanket `rm -rf ~/Library/Caches/*` in a GUI app. |
| **User logs** | `~/Library/Logs/` · `~/Library/Logs/DiagnosticReports/` | Yes | 10–500 MB | Safe. Loses historical crash data only. |
| **Xcode junk** | `~/Library/Developer/Xcode/DerivedData/` · `~/Library/Developer/Xcode/iOS DeviceSupport/` (+ watchOS/tvOS/visionOS siblings) · `~/Library/Developer/Xcode/DocumentationCache/` · `~/Library/Developer/CoreSimulator/Caches/` · `~/Library/Caches/com.apple.dt.Xcode` · `~/Library/Developer/Xcode/DerivedData/CompilationCache.noindex` · `ModuleCache.noindex` | Yes (rebuild on next build/launch) | 5–50 GB (DerivedData) | **Quit Xcode + Simulator first.** Trust Xcode → Settings → Locations arrow over the default path (custom `derivedDataPath` possible). `xcrun simctl delete unavailable` for dead simulators. |
| **Xcode Archives — NOT junk** | `~/Library/Developer/Xcode/Archives/` (`.xcarchive` + dSYMs) | **No — irreplaceable** | Varies | Holds shipped builds + symbols for App Store crash logs. **Never auto-delete.** CMM lists it under Xcode Junk but a safe implementation must exclude or gate it behind explicit review. |
| **Mail attachments** | `~/Library/Containers/com.apple.mail/Data/Library/Mail Downloads/` + Mail store under `~/Library/Mail/` | Server copy remains | 100 MB–GBs | Only local copies already on the server. |
| **Trash bins** | `~/.Trash/` · `/Volumes/<external>/.Trashes/<uid>/` · Mail Trash (`~/Library/Mail/.../Trash`) | — | Varies | Empty *all* locations. |
| **Broken preferences** | `~/Library/Preferences/*.plist` (orphaned / corrupt) | Yes | Small | Must validate plist parses + bundle ID no longer installed before flagging. |
| **Document versions** | `~/Library/Containers/com.apple.*/...` + `.DocumentRevisions-V100` on volumes | Yes (re-versioned) | Varies | Versions of edited documents. |
| **iOS device backups** | `~/Library/Application Support/MobileSync/Backup/` | No (user data) | GBs | Direct edition only. Gate behind review — these are *backups*, not junk. |
| **Language files** | Inside each `.app`: `Contents/Resources/*.lproj/` (e.g. `fr.lproj`, `de.lproj`) | App updates restore them | 10s–100s MB total | Keep the user's system language; delete others. **Breaks code signature if you modify the bundle** — CMM does this in direct edition; a safe OSS app should *not* modify signed bundles. |
| **Universal binaries** | Inside each `.app`: `Contents/MacOS/<exe>` (fat binary, `lipo -info`) | No (re-download on update) | ~50% of app size | Keep only the running arch slice (`lipo -thin arm64`). **Breaks code signature** — same warning as above. Direct edition only. |
| **DMG / installers** | `~/Downloads/*.dmg` · `~/Downloads/*.pkg` · `/Applications/*.dmg` leftovers | No | Varies | Old installers. Safe if the app is installed. |
| **Per-user temp** | `/private/var/folders/<xx>/<hash>/T/` · `.../C/` (per-user) | Yes (auto-purged under pressure) | 1–5 GB | System purges automatically; manual delete is safe with apps quit. |
| **Electron app caches** | `~/Library/Application Support/<Slack|Discord|VS Code>/Cache/` etc. | Yes | 200 MB–3 GB each | Inside Application Support, not Caches — easy to miss. |
| **Homebrew cache** | `~/Library/Caches/Homebrew/` | On next install | 500 MB–10 GB | `brew cleanup` is the correct tool; don't hand-delete. |
| **QuickLook / font caches** | `~/Library/Caches/com.apple.quicklook.ThumbnailsAgent/` · font caches via `atsutil` | Yes | Small | `qlmanage -r cache` resets. |

#### 2.1.2 System-level junk (admin / privileged helper needed; direct edition only)

| Category | Exact paths | Regenerates? | Notes |
|---|---|---|---|
| **System caches** | `/Library/Caches/` · `/System/Library/Caches/` | Yes | **Leave `/System/Library/Caches` alone** in a safe implementation (see §6). `/Library/Caches` needs admin; restart after clearing. |
| **System logs** | `/Library/Logs/` · `/private/var/log/` | Yes (rotation) | macOS rotates automatically. |
| **Broken login items** | `/Library/Preferences/loginwindow.plist` refs + `~/Library/Preferences/loginwindow.plist` | — | Pointers to apps no longer installed. |
| **Deleted users** | `/Users/<deleted-user>/` residue · `/Library/Preferences/DirectoryService` | — | Direct edition only. |
| **Kernel / dyld caches** | `/System/Volumes/Preboot/.../boot/*/System/Library/dyld/` | Yes (rebuilt) | **Never touch manually.** SIP-protected. Listed here so you know what *not* to scan. |

#### 2.1.3 What CleanMyMac actually scans (summary)

CMM's System Junk groups map to the tables above: *User Cache Files,
System Cache Files, User Log Files, System Log Files, Language Files,
Universal Binaries, Broken Preferences, Broken Login Items, Document
Versions, iOS Device Backups, Deleted Users, Xcode Junk*. The App Store
edition can only do the user-level subset (see §3.2). **A safe
implementation deletes contents of cache/log folders, never the folders
themselves, and never anything under `/System`.**

### 2.2 App Uninstallation — complete removal beyond drag-to-Trash

Dragging an app to Trash removes **only the bundle**. Everything below stays
behind. A complete uninstaller must find, size, explain, and Trash *all* of
these — and nothing else.

#### 2.2.1 The allowlist (nothing outside these paths is ever a candidate)

**User Library (`~/Library/`):**

```
~/Library/Application Support/<bundle-id-or-name>/
~/Library/Application Support/<vendor>/<app>/
~/Library/Caches/<bundle-id>/
~/Library/Preferences/<bundle-id>.plist
~/Library/Preferences/ByHost/<bundle-id>.<host-uuid>.plist
~/Library/Logs/<bundle-id>/
~/Library/Containers/<bundle-id>/
~/Library/Group Containers/<group-id>/          # e.g. group.com.example.app
~/Library/Saved Application State/<bundle-id>.savedState/
~/Library/HTTPStorages/<bundle-id>/
~/Library/WebKit/<bundle-id>/
~/Library/Cookies/<bundle-id>.binarycookies
~/Library/Application Scripts/<group-id>/
~/Library/LaunchAgents/<label>.plist
~/Library/Services/<app>.workflow/             # Automator services
~/Library/Application Support/CrashReporter/<app>_<version>_<uuid>.plist
~/Library/Preferences/<bundle-id>.plist.lockfile (transient)
```

**System Library (`/Library/` — admin needed; v0.2+ for Banish):**

```
/Library/Application Support/<bundle-id>/
/Library/Caches/<bundle-id>/
/Library/Preferences/<bundle-id>.plist
/Library/Logs/<bundle-id>/
/Library/LaunchAgents/<label>.plist
/Library/LaunchDaemons/<label>.plist
/Library/PrivilegedHelperTools/<helper-label>   # SMJobBless-era helpers
/Library/Receipts/<installer-id>.plist          # pkgutil receipts (see §2.2.3)
```

**The bundle itself:**

```
/Applications/<App>.app
~/Applications/<App>.app
/Applications/Utilities/<App>.app               # list, never offer removal for Apple apps
/System/Applications/<App>.app                  # list, never offer removal
```

#### 2.2.2 Discovery & matching (how to attribute files to an app)

1. **Enumerate apps:** scan `/Applications` + `~/Applications` (+ list
   `/System/Applications`, `/Applications/Utilities` as read-only).
   Read `Contents/Info.plist` directly (`CFBundleIdentifier`,
   `CFBundleName`, `CFBundleDisplayName`, `CFBundleExecutable`) — do not
   launch the app to discover it.
2. **Enumerate helper bundles** for extra bundle IDs:
   `Contents/Library/LoginItems/*.app`, `Contents/XPCServices/*.xpc`,
   `Contents/Frameworks/*.framework` (check its `Info.plist`),
   nested `*.app` inside `Contents/`. Each helper ID is a High-confidence
   match for its parent.
3. **Icon + running state:** `NSWorkspace.shared.icon(forFile:)` for the
   icon; `NSWorkspace.shared.runningApplications` matched by bundle ID
   for "running — quit first?" UX.
4. **Match Library items by confidence (Banish's core IP — adopt this):**

   | Confidence | Rule | Preselected? |
   |---|---|---|
   | **High** | Exact bundle ID (`com.example.app`); helper ID = main ID + suffix/prefix; exact `group.<id>` / `<teamid>.<id>` container name | ✅ Yes |
   | **Likely** | Plain app-name match inside a known Library dir at depth ≤ 2; vendor folder + app folder (`Google/Chrome`) | ⚠️ No — user ticks |
   | **Review** | Name without dots in base names only; never generic words (`App`, `Data`, `Media`, `Helper`) | ❌ No — shown greyed with reason |
   | **Never** | `com.apple.*`; anything resolving (after `resolvingSymlinksInPath()`) outside the allowlist; a Group Container if another installed app shares that team/group | ❌ Never shown as candidate |

5. **Size each candidate:** `FileManager.enumerator` summing
   `totalFileAllocatedSize` (fallback `fileSize`). Label sizes
   *approximate* — APFS clones/compression make naive sums optimistic.
6. **Reason string per candidate:** every item shows *why* it matched
   ("Bundle ID matches `com.example.app`", "Helper bundle
   `com.example.app.helper`", "Vendor folder `Google` + app name `Chrome`").
   No reason → no candidate.

#### 2.2.3 Install receipts (`pkgutil`) — the advanced frontier

Apps installed via `.pkg` drop files outside `~/Library` (e.g. in
`/usr/local`, `/opt`, `/Library/Frameworks`). `pkgutil --files <id>` lists
them; `pkgutil --pkgs` enumerates receipts in `/Library/Receipts/`.
Only DiskSift does this today (research.md §4.6). **Banish v0.3+ candidate:**
show receipt files as a separate "Installer files" group, never auto-select.

#### 2.2.4 Removal sequence (the safe order)

```
1. Confirm with user (grouped list, sizes, confidence, reasons, "keep my documents" toggle)
2. Quit running app (prompt; NSWorkspace.terminate / AppleScript only as fallback)
3. Boot out user LaunchAgents:  launchctl bootout gui/<uid>/<label>
   (before trashing the plist, so the agent doesn't respawn mid-delete)
4. Trash the bundle + every ticked Library item via FileManager.trashItem
   (record {original, trashed, date, size} in history.json)
5. For system-level items (/Library/...): privileged helper (see §3.3) or
   hand off to `sudo` / Homebrew (`brew uninstall --cask --zap`) — never silently fail
6. Show report: "Freed X GB · N items trashed · Undo available in History"
```

**Reset App** (CMM X feature, worth stealing): delete the app's
`Application Support` + `Caches` + `Preferences` + `Saved State` *without*
deleting the bundle or user documents — returns the app to first-launch
state. Useful for "app won't open" troubleshooting. Banish could add this
as a "Reset" button on the app detail screen (v0.2).

### 2.3 System Maintenance & Optimization — exact commands & APIs

> **Principle:** prefer the *system API* over the *shell command* where one
> exists; prefer the *shell command* over hand-rolling file deletion where
> the system owns the cache. Every `sudo` command below needs admin —
> in a GUI app that means the privileged helper (§3.3), never an
> `osascript` password prompt (anti-pattern, see §3.3).

| Task | Exact command / API | What it does | Safe? | App Store? |
|---|---|---|---|---|
| **Flush DNS Cache** | `sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder` | Clears Directory Service cache + restarts mDNSResponder (launchd respawns it empty). Silent on success. | ✅ Instant, rebuilds on next lookup | ❌ (needs root) |
| **Free Up Purgeable Space** | No direct command. Trigger via `diskutil apfs list` / `diskutil apfs deleteSnapshot` for *specific* snapshots, or let macOS reclaim under pressure. GUI cleaners "trigger" reclaim by allocating/freeing. | Reclaims APFS purgeable space (local TM snapshots, iCloud cached copies) | ⚠️ Only delete *named* snapshots; never blanket-delete | ❌ |
| **Reindex Spotlight** | `sudo mdutil -E /` (startup disk; replace `/` with volume path for externals) · check with `mdutil -s /` | Erases index, schedules full re-crawl (15–90 min on large drives). Search incomplete during rebuild. | ✅ Files untouched; CPU spike expected | ❌ |
| **Repair Disk Permissions** | **Deprecated.** `diskutil repairPermissions /` no longer exists on modern macOS (SIP era). CMM's "Repair Disk Permissions" is legacy — a modern app should *not* ship it, or should map it to `diskutil verifyVolume` (read-only check). | Was: fix `/Library` etc. permissions | ⚠️ Mostly no-op today | ❌ |
| **Periodic Scripts** | `sudo periodic daily|weekly|monthly` (runs `/etc/periodic/*` scripts) | Runs macOS's own maintenance scripts (log rotation, cache cleanup) | ✅ | ❌ |
| **Free Up RAM** | **No safe API.** `sudo purge` (writes free pages to disk — *slows* the machine). Real "free RAM" = quit heavy apps (`NSWorkspace.terminate`). | Frees *inactive* pages; macOS already manages RAM | ❌ Snake oil — do not ship as "optimization" | ❌ |
| **Speed Up Mail** | Rebuild Mail index: `~/Library/Mail/V*/MailData/Envelope Index` + `sqlite3` vacuum; or `mdutil` for Mail store | Rebuilds envelope index | ⚠️ Quit Mail first; verify index rebuilds | ❌ |
| **Thin Time Machine Snapshots** | `tmutil thinlocalsnapshots / <bytes> <urgency>` · list with `tmutil listlocalsnapshots /` | Deletes local TM snapshots down to a size budget | ⚠️ Only thin, never delete the backup disk | ❌ |
| **QuickLook cache** | `qlmanage -r cache` (no sudo) · `qlmanage -r` (reset server) | Rebuilds thumbnail previews | ✅ | ✅ |
| **Font cache** | `sudo atsutil databases -remove` | Clears font caches (garbled text fix) | ✅ | ❌ |
| **Finder/Dock glitch** | `killall Finder; killall Dock` | Restarts UI processes | ✅ | ✅ (own user) |
| **Login Items** | API: `SMAppService.mainAppService` / `SMAppService.agentService` (macOS 13+) · legacy: `SMLoginItemSetEnabled` · CLI: `osascript -e 'tell application "System Events" to delete login item ...'` (avoid) | List/enable/disable login items | ✅ | ✅ |
| **Background Items** | API: `SMAppService.daemonService(plistName:)` / `agentService` · inspect: `sfltool dumpbtm` (BTM database) · CLI: `launchctl list` / `launchctl print gui/<uid>` | List/disable daemons & agents ("Allow in the Background") | ✅ | ✅ |
| **Heavy consumers / hung apps** | API: `host_processor_info` + `task_info` (CPU/RAM per process) · `NSWorkspace.shared.runningApplications` (hung = no response to events) | Top-process list; quit hung app | ✅ | ✅ |
| **Empty Trash (all locations)** | API: `FileManager.trashItem` per item (preferred) · CLI: `rm -rf ~/.Trash/*` (avoid — no Undo) | Empties Trash | ⚠️ Only on explicit confirm | ✅ (user Trash) |

#### 2.3.1 Swift: running a maintenance command safely

```swift
import Foundation

/// Run a maintenance command via Process. Never interpolate user input
/// into the command string — pass arguments as an array.
func runMaintenanceCommand(_ launchPath: String, arguments: [String]) async throws {
    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        process.terminationHandler = { p in
            if p.terminationStatus == 0 { cont.resume() }
            else { cont.resume(throwing: NSError(domain: "Maintenance", code: Int(p.terminationStatus))) }
        }
        do { try process.run() } catch { cont.resume(throwing: error) }
    }
}

// Flush DNS (requires root — route via privileged helper, §3.3):
// try await runMaintenanceCommand("/usr/sbin/dscacheutil", arguments: ["-flushcache"])
// try await runMaintenanceCommand("/usr/bin/killall", arguments: ["-HUP", "mDNSResponder"])

// Reindex Spotlight (requires root):
// try await runMaintenanceCommand("/usr/bin/mdutil", arguments: ["-E", "/"])
```

> **Banish note:** Banish needs *none* of the `sudo` rows for v0.1.
> The only maintenance-adjacent call is `launchctl bootout gui/<uid>/<label>`
> for the app being uninstalled (user-level, no sudo). Ship Background
> Items *audit* (read-only list + disable via `SMAppService`) in v0.3.

### 2.4 Space Lens — fast recursive disk-usage visualizer without freezing the UI

Space Lens (and DaisyDisk/GrandPerspective/MacDirStat) is a **filesystem
walk + layout + render** pipeline. The UI freezes when any of the three
runs on the main thread. The production architecture:

#### 2.4.1 Scan engine (background, parallel, streaming)

```
User picks volume/folder
  → ScanCoordinator (MainActor) starts FileScanner (background Task)
    → Work-stealing thread pool (≤4–8 concurrent directories)
      → getattrlistbulk(2) per directory (batched metadata, not per-file stat)
      → fstatat for mount/inode identity; readdir fallback on exotic FS
      → Dedup hard links by (st_dev, st_ino); count once
      → Never follow symlinks; never cross volumes (skip firmlink targets
        like /System/Volumes/Data when scanning /)
      → Skip iCloud dataless placeholders (don't download cloud files to measure them)
      → Build FileNode tree (name, allocatedSize, isDirectory, children)
      → Stream ScanEvents (progress, partial tree) over AsyncStream
    → ScanCoordinator throttles UI updates to ~50 ms (don't publish per-file)
    → Cancellation: stop scheduling new work; in-flight readdir must return
      before the worker exits (cooperative cancel via Task.checkCancellation)
```

Key performance facts (from MacDirStat/DiskSeer benchmarks):

- `getattrlistbulk` is ~5–10× faster than per-file `stat` on large trees.
- A 1.1 M-file home folder scans in ~4.5 s; a 1.65 M-file data volume in
  ~13 s (~520 MB RAM) with a work-stealing pool.
- **Allocated size** (`st_blocks * 512`) is the correct metric — it matches
  what Finder/Storage reports and handles APFS compression/sparse files.
  `fileSize` (logical) under-reports compressed VM images etc.
- **Hard links counted once** (inode dedup), **symlinks not followed**,
  **other volumes not crossed** — otherwise sizes double-count or the scan
  wanders onto an external drive.
- **Protected/unreadable folders** must be marked *incomplete* (access
  denied), never shown as empty. Without FDA, other apps' containers are
  unreadable — the map must say so (see §3.4).

#### 2.4.2 Layout (squarified treemap vs sunburst)

- **Squarified treemap** (Bruls et al.): recursively partition the
  rectangle so tiles are as square as possible (minimizes worst aspect
  ratio). Sort children by size descending first. Cap at ~60 tiles per
  level (smaller tiles are noise). Packages (`.app`, `.photoslibrary`)
  stay *single atomic tiles* at any depth.
- **Sunburst** (DaisyDisk-style): same tree, concentric rings; center =
  current folder; hover highlights the full path. Full-circle sectors
  (start == end) need special hit-testing.
- **Colour:** by kind (folder/video/archive/app), by age, or by top-level
  folder. Tile labels pick black/white from WCAG luminance of the tile's
  own colour (contrast AA in both colour schemes).

#### 2.4.3 Rendering (SwiftUI Canvas, main thread only for draw)

```swift
// Pseudocode — layout runs on a background Task, Canvas only draws.
struct SpaceLensView: View {
    @State private var tree: FileNode?        // built by scanner
    @State private var layout: [TileRect] = [] // squarified, background-computed
    @State private var path: [FileNode] = []   // breadcrumb stack

    var body: some View {
        Canvas { context, size in
            for tile in layout {
                context.fill(Path(tile.rect), with: .color(tile.color))
                if tile.labelFits { context.draw(tile.label, in: tile.rect) }
            }
        }
        .onTapGesture { location in
            if let tile = hitTest(location) { drillInto(tile.node) }
        }
        .onHover { hovering in /* tooltip with name + size */ }
    }
}
```

- **Drill-down:** click a folder tile → re-layout its children (one level
  only — "measure in parallel at one level, so it's fast"). Breadcrumbs
  to go back. Backspace = up one level.
- **Actions from the map:** right-click → *Show in Finder* / *Move to Trash*
  (through the Safety Gate, §6). Protected system paths render **view-only**.
- **Banish relevance:** ✅ *Reuse this pipeline verbatim for a v0.3 Space
  Lens.* Start at Home; offer Applications / whole disk / any folder from
  a Location menu. One scan per target, cached in the view model so
  switching treemap↔sunburst doesn't rescan.

### 2.5 Other modules — mechanics worth knowing (even if you don't build them)

| Module | Algorithm | Key APIs / notes |
|---|---|---|
| **Duplicates** | Group by file size → partial hash (first/last 4 KB, SHA-256) → full SHA-256 only for collisions. "My files" scope skips app data/caches. | `CryptoKit` SHA-256. Never hash file *contents* of other apps' containers without FDA. |
| **Similar Images** | Perceptual hash (pHash/dHash) → Hamming-distance clustering → near-duplicate groups (burst shots). | `Vision` framework (`VNGenerateImageFeaturePrintRequest`) for embeddings. Privacy-sensitive — reads photo pixels. |
| **Large & Old Files** | Walk home folder; filter by `allocatedSize` + `contentAccessDate` / `lastUsedDate`. | `FileManager` resource values. Exclude Library caches (that's Cleanup's job). |
| **Malware (Moonlock)** | Signature/hash DB + heuristic patterns; scan locations: app bundles, launch items, browser extensions, DMGs, archives, mail attachments, USB drives. Real-time = `FSEvents` / Endpoint Security on new files. | Endpoint Security (`ES`) framework for real-time (needs entitlement + approval). **Do not build for Banish.** |
| **Updater (Sparkle)** | Read each app's `SUFeedURL` (appcast XML) → compare `CFBundleShortVersionString` → download signed `.dmg`/`.zip` → verify Ed25519 signature → install. | Sparkle framework (embed `Sparkle.framework` + `Updater.app`/`Downloader.xpc`). MAS apps update via `AppStore` APIs only. **Do not build for Banish** (non-goal). |
| **Cloud Cleanup** | OAuth per service (iCloud via CloudKit, Google Drive API, OneDrive Graph, Dropbox API) → list files by size → delete via API. | `CloudKit`, `GTLRDrive`, `MSGraph`. **Do not build for Banish.** |
| **Shredder** | Overwrite file data (zeros/random) N passes → delete. On APFS/SSD, overwrite does *not* guarantee erasure (wear leveling, clones). | `FileHandle.write` + `fsync`. **Do not build** — contradicts Trash+Undo. |

---

## 3. macOS Security, Sandboxing & Permissions (Crucial Hurdles)

### 3.1 The four systems you must understand

#### App Sandbox

- **What:** A macOS security boundary that confines an app to its own
  container (`~/Library/Containers/<bundle-id>/Data/`) + explicitly
  entitled resources (files the user picks, network, etc.). A sandboxed
  app **cannot** read other apps' containers, `/Library/Caches`,
  `/System/Library`, or run `sudo` commands — even with FDA.
- **Entitlements:** `com.apple.security.app-sandbox`,
  `com.apple.security.files.user-selected.read-write`,
  `com.apple.security.files.downloads.read-write`, etc. Each entitlement
  is a capability the App Store reviews.
- **Who has it:** Every Mac App Store app (mandatory). Direct-distribution
  apps *may* be sandboxed or not — CleanMyMac's direct edition is
  **not** sandboxed, which is why it can clean system caches.
- **Banish:** Ship **non-sandboxed** (direct DMG, Developer ID signed).
  A sandboxed uninstaller cannot read other apps' containers — the core
  job. (Pearcleaner, PureMac, MacSai all ship non-sandboxed for this reason.)

#### System Integrity Protection (SIP)

- **What:** Kernel-enforced protection of `/System`, `/bin`, `/sbin`,
  `/usr` (except `/usr/local`), and loaded kernel extensions. Even `root`
  cannot modify SIP-protected paths without disabling SIP in Recovery.
- **Why it matters:** SIP is *why* "Repair Disk Permissions" is deprecated
  and *why* no cleaner can (or should) touch `/System/Library/Caches`,
  dyld caches, or system binaries. **Never ask users to disable SIP.**
  If a feature needs SIP off, the feature is wrong.
- **Check:** `csrutil status` (Terminal). A cleaner should *detect* SIP
  and refuse to scan SIP paths, not try to bypass it.

#### Full Disk Access (FDA) + TCC

- **What:** TCC (Transparency, Consent, and Control) is macOS's permission
  database (`~/Library/Application Support/com.apple.TCC/TCC.db` — itself
  SIP/TCC-protected). FDA is the TCC category that lets an app read
  *other apps' data* (Mail, Messages, Safari, other containers, Time
  Machine backups, admin settings for all users).
- **Critical:** **There is no API to request FDA programmatically.**
  The user must toggle the app on in System Settings → Privacy &
  Security → Full Disk Access. The app can only deep-link there:
  `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`
  (macOS 26/27: `x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles`).
- **Detection:** try to read a known-protected path (e.g. another app's
  container or `~/Library/Mail/`); if it throws `EPERM` / returns empty
  where it shouldn't, FDA is missing. **Say which results are incomplete.**
- **macOS 27 addition:** Privacy → Files & Folders gains an "other app
  data" consent layer. Cleaners must handle the new prompt gracefully.

#### Gatekeeper + Notarization + Hardened Runtime

- **Gatekeeper:** macOS blocks unsigned/unnotarized apps ("unidentified
  developer"). Direct-distribution apps must be **Developer ID signed +
  notarized + stapled** (`notarytool` + `stapler`) to open without
  right-click → Open.
- **Hardened Runtime:** required for notarization; restricts JIT, unsigned
  executables, debugging. Entitlements must be minimal and justified.
- **Banish:** budget for Apple Developer ID ($99/yr) for notarized
  releases, or document the `xattr -dr com.apple.quarantine` /
  right-click-open path for ad-hoc builds. Homebrew cask once notarized.

### 3.2 Mac App Store vs Direct DMG — the feature matrix

This is MacPaw's own published matrix (support KB, Oct 2026), condensed.
**Every ❌ is a sandbox limitation, not a product choice.**

| Feature | MacPaw Store (DMG) | Setapp | Mac App Store |
|---|:---:|:---:|:---:|
| System Junk: User Cache / User Logs / Broken Prefs / Doc Versions / Xcode Junk | ✅ | ✅ | ✅ |
| System Junk: System Cache / System Logs / Language Files / Universal Binaries / Broken Login Items / Deleted Users / iOS Backups | ✅ | ✅ | ❌ |
| Mail Attachments · Trash Bins (all) | ✅ | ✅ | ✅ |
| Malware Removal (on-demand) | ✅ | ✅ | ✅ |
| Privacy: Safari / Wi-Fi Networks / App Permissions | ✅ | ✅ | ❌ |
| Maintenance: Flush DNS / Purgeable / RAM / Periodic Scripts / Spotlight / Disk Permissions / Speed Up Mail / Thin Snapshots | ✅ | ✅ | ❌ |
| Login Items · Background Items | ✅ | ✅ | ✅ |
| Uninstaller · File Leftovers · Installers | ✅ | ✅ | ✅ |
| Updater: Sparkle / Custom | ✅ | ✅ | ✅ |
| Updater: App Store / macOS updates | Shown only | Shown only | ❌ |
| My Clutter (Large/Old/Duplicates/Similar/Downloads) | ✅ | ✅ | ✅ |
| Space Lens · Cloud Cleanup | ✅ | ✅ | ✅ |
| Menu: Protection Monitor / malware alerts | ✅ | ✅ | ❌ |

**Rule of thumb:** if it touches `/Library`, `/System`, another app's
container, or needs `sudo` → **direct only**. If it only touches the
user's own files + standard APIs → **App Store OK**.

> **Banish decision:** Direct DMG only. The uninstaller's core job
> (reading other apps' containers) is impossible sandboxed. Do not
> ship a crippled App Store edition — it would be a worse product
> with the same FDA ask.

### 3.3 Privileged helper tools — `SMJobBless` (legacy) vs `SMAppService` (modern)

When an app needs `root` (clean `/Library/Caches`, boot out a system
LaunchDaemon, delete `/Library/LaunchDaemons/*.plist`), it cannot `sudo`
itself. It installs a **small privileged helper** that runs as root via
`launchd`, talks to the app over **XPC**, and validates every request.

#### 3.3.1 `SMJobBless` — deprecated, do not start new code with it

- Introduced macOS 10.6, **deprecated in macOS 13** (`__OSX_DEPRECATED(10.6, 13.0, "Please use SMAppService instead")`). Still works, but new designs must use `SMAppService`.
- **Contract:**
  1. App + helper both code-signed (same team).
  2. App `Info.plist` → `SMPrivilegedExecutables`: `{ "<helper-label>": "<code-signing requirement>" }`.
  3. Helper embeds `Info.plist` with `SMAuthorizedClients` (requirement strings for allowed callers).
  4. Helper embeds a launchd plist in the `__TEXT,__launchd_plist` Mach-O section (`-sectcreate` at link time). `Label` is the only required key.
  5. Helper lives at `Contents/Library/LaunchServices/<label>` (filename == label). Framework installs it to `/Library/PrivilegedHelperTools/<label>`.
- **Limits:** cannot be called from inside a sandbox; authorization prompt per install; plist/program fixed by the framework (pass params over XPC, never argv).

#### 3.3.2 `SMAppService` — the modern API (macOS 13+)

```swift
import ServiceManagement

// Register a LaunchDaemon (plist lives in Contents/Library/LaunchDaemons/)
let service = SMAppService.daemon(plistName: "com.example.app.helper.plist")
do {
    try service.register()   // prompts for admin auth + Login Items approval
} catch {
    // handle SMAppServiceError
}

// Check status
switch service.status {
case .notRegistered: break
case .enabled: break
case .requiresApproval: // user must approve in System Settings → General → Login Items & Extensions
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.loginitems")!)
case .notFound: break
@unknown default: break
}

// Unregister (removes the daemon; re-registering after approval doesn't re-prompt)
try service.unregister()
```

- **Operational constraints (macOS 27 SDK):**
  - Apps containing daemons **must be notarized**.
  - Plist may use `BundleProgram` so the app stays relocatable.
  - If the plist/executable changes, re-register or it may not launch.
  - For boot-time startup, the app should live in `/Applications`.
  - Daemon plist + executable stay **inside the app bundle** (no longer
    copied to `/Library/LaunchDaemons` / `/Library/PrivilegedHelperTools`).
- **Sandbox caveat (macOS 14.2+):** a sandboxed app *can* register an
  `SMAppService` daemon, but the **daemon itself must be sandboxed** —
  which then cannot freely write `/Library`. For a cleaner that must
  delete `/Library` files, ship **non-sandboxed app + non-sandboxed
  daemon** (direct distribution). Temporary-exception entitlements exist
  but are App Store-hostile.
- **XPC protocol discipline:**
  1. On connect, ask the helper for its protocol/build version *first*.
  2. If installed helper < bundled helper, re-register (framework replaces
     it only if the app still satisfies `SMPrivilegedExecutables`).
  3. Reconnect + re-verify version. If unchanged, **stop and report** —
     looping `register()` cannot fix a requirement mismatch.
  4. Helper must verify the caller's code signature on *every* request
     (XPC peer audit token → `SecCodeCheckValidity`), and refuse
     non-admin / non-matching callers. Never trust argv or plist params.

#### 3.3.3 Anti-patterns (never do these)

| Anti-pattern | Why it's wrong |
|---|---|
| `osascript -e 'do shell script "rm -rf /Library/..." with administrator privileges'` | Password prompt in a script; no code-signing validation; App Store rejects; users (rightly) distrust it. |
| `AuthorizationExecuteWithPrivileges` (setuid helper) | Legacy; replaced by `SMJobBless`/`SMAppService`. |
| Helper that runs arbitrary shell commands from the app | Privilege-escalation vulnerability. Helper must expose *typed* operations ("delete these allowlisted paths") and validate each path against the allowlist (§2.2.1) + symlink-escape check (§6). |
| Asking the user to disable SIP | Never. See §3.1. |

> **Banish note:** Banish v0.1 needs **no helper** (user-level Trash only).
> v0.2 system-level removals (`/Library/LaunchDaemons`, etc.) should use
> `SMAppService` + XPC with the discipline above — or hand off to
> `sudo` in Terminal / `brew uninstall --zap` with clear instructions.
> Do not ship a helper until the user-level product is trusted.

### 3.4 FDA onboarding UX (the pattern to copy)

1. **Detect** denial (try reading a protected path; check `TCC.db` indirectly via failure).
2. **Banner, don't block:** "Full Disk Access is off — scans may miss other
   apps' leftovers. [Open System Settings] [Continue without it]".
   Name *which* results are incomplete. Never show a "clean" report that
   is actually a permission failure.
3. **Deep-link** to the FDA pane + "Reveal Banish in Finder" so the user
   can drag the right bundle into the list (macOS requires manual toggle).
4. **Re-check** on return to the app (observe `NSWorkspace` activation /
   poll the protected path). Update the banner live.
5. **Explain why** in one sentence: "Banish needs FDA to see leftovers
   from other apps. It only reads file names/sizes — it never uploads
   anything." (Banish: no networking at all — say so.)

---

## 4. Recommended Tech Stack for "Vibe Coding"

### 4.1 Language & UI framework

| Choice | Recommendation | Why |
|---|---|---|
| **Language** | **Swift 6** (strict concurrency) | Native, type-safe, `async/await`, `AsyncStream`, `@Observable`. Every serious 2026 Mac cleaner (PureMac, Pearcleaner, MacSai, MacDirStat) is Swift. |
| **UI** | **SwiftUI** (macOS 14+ / 15+) + **AppKit bridges** where SwiftUI is weak | SwiftUI for windows, lists, `Canvas` (Space Lens), `MenuBarExtra`, `Charts`. AppKit for `NSWorkspace`, `NSStatusItem`, `NSPopover`, file panels, `NSOpenPanel`. Bridge via `NSViewRepresentable` / `NSViewControllerRepresentable` — don't rewrite AppKit in SwiftUI. |
| **Concurrency** | `async/await` + `Task` + `AsyncStream` + `@Observable` (not `ObservableObject` for new code) | Scanner streams progress; UI throttles. Swift 6 strict checking catches data races the compiler can prove. |
| **Persistence** | `Codable` JSON (`history.json`) for MVP; `SwiftData` / SQLite only if history grows | Banish history is `{original, trashed, date, size}` per item — JSON is enough and human-readable (trust!). |
| **Shelling out** | `Foundation.Process` with argument arrays (never string interpolation) | For `launchctl`, `mdutil`, `dscacheutil`, `pkgutil`, `brew`. See §2.3.1. |
| **Charts / maps** | SwiftUI `Canvas` (custom treemap/sunburst) + `Charts` for simple bars/graphs | `Canvas` is the only SwiftUI primitive fast enough for 60+ tiles at 60 fps. `Charts` for Menu Bar graphs. |
| **Menu Bar** | `MenuBarExtra` (MVP) → `NSStatusItem` (if you need custom popover control) | See §1.5.3. |
| **Privileged work** | `SMAppService` + XPC (`NSXPCConnection`) | See §3.3. Only when needed. |
| **File ops** | `FileManager` (`enumerator`, `trashItem`, `moveItem`) + POSIX (`getattrlistbulk`, `opendir`/`readdir`/`fstatat`) for the scanner | `FileManager` for correctness; POSIX for speed (§2.4). |
| **Crypto / hashing** | `CryptoKit` (SHA-256) | Duplicates (if ever built). |
| **Networking** | **None for Banish.** Sparkle only if you ship an updater. | "No networking" is a trust feature. Say it in the README. |

**SwiftUI vs AppKit — the honest split:**

- SwiftUI wins: declarative lists, `Canvas`, `MenuBarExtra`, `Charts`,
  `@Observable` state, dark-mode/glass for free, accessibility.
- AppKit wins: `NSWorkspace` (icons, running apps, file URLs), `NSOpenPanel`,
  `NSStatusItem` popovers, `NSAlert` (custom buttons), drag-and-drop
  (`NSItemProvider`), `NSCollectionView` for huge lists.
- **Rule:** SwiftUI shell + AppKit services. Don't fight SwiftUI's
  limitations (e.g. no `NSTableView` cell reuse) — use `NSViewRepresentable`
  for the one view that needs it.

### 4.2 Project structure (AI-agent-friendly, module-by-module)

The structure below is designed so an AI coding assistant can build one
module at a time without touching others. It mirrors Banish's planned
layout (research.md §6: `BanishCore` library + `Banish` app) and PureMac/
MacSai conventions.

```
Banish/
├── Package.swift                  # SPM: BanishCore (lib) + Banish (app) + tests
├── Banish.xcodeproj/              # Generated by XcodeGen (project.yml) — commit it
├── project.yml                    # XcodeGen: targets, entitlements, signing, helper
├── Sources/
│   ├── BanishCore/                # Pure logic, NO UI. Testable on Linux/CI fixtures.
│   │   ├── Models/
│   │   │   ├── InstalledApp.swift         # bundleID, name, path, version, icon
│   │   │   ├── LeftoverCandidate.swift    # path, size, confidence, reason
│   │   │   └── HistoryEntry.swift         # original, trashed, date, size
│   │   ├── Discovery/
│   │   │   ├── AppDiscovery.swift         # /Applications scan, Info.plist, helpers
│   │   │   └── LeftoverMatcher.swift      # confidence rules (§2.2.2)
│   │   ├── Scanner/
│   │   │   ├── SizeCalculator.swift       # FileManager.enumerator + allocatedSize
│   │   │   └── SpaceLensScanner.swift     # getattrlistbulk pool (§2.4) — v0.3
│   │   ├── Safety/
│   │   │   ├── Allowlist.swift            # §2.2.1 paths — the ONLY candidates
│   │   │   ├── NeverTouch.swift           # §6.1 — com.apple.*, SIP, symlinks
│   │   │   └── SafetyGate.swift           # final check before any Trash
│   │   ├── Removal/
│   │   │   ├── TrashService.swift         # FileManager.trashItem + history.json
│   │   │   └── LaunchAgentService.swift   # launchctl bootout
│   │   ├── Permissions/
│   │   │   └── FullDiskAccess.swift       # detect + deep-link (§3.4)
│   │   └── Maintenance/                   # ONLY if building a generic cleaner
│   │       └── MaintenanceTasks.swift     # §2.3 table as typed operations
│   └── Banish/                    # SwiftUI app — thin views, no logic
│       ├── BanishApp.swift                # @main, WindowGroup, MenuBarExtra
│       ├── Views/
│       │   ├── AppListView.swift          # sidebar + search + size sort
│       │   ├── AppDetailView.swift        # grouped candidates + checkboxes
│       │   ├── HistoryView.swift          # Put Back
│       │   ├── SpaceLensView.swift        # Canvas treemap — v0.3
│       │   └── OnboardingView.swift       # FDA banner + deep-link
│       ├── ViewModels/                    # @Observable, one per view
│       └── MenuBar/                       # MenuBarExtra popover — v0.3
├── Tests/
│   ├── BanishCoreTests/
│   │   ├── LeftoverMatcherTests.swift     # temp-dir fixtures, no real Library
│   │   ├── SafetyGateTests.swift          # symlink escape, group containers
│   │   └── SizeCalculatorTests.swift
│   └── Fixtures/                          # fake ~/Library trees on disk
├── Scripts/
│   ├── build-app.sh                       # SPM → dist/Banish.app bundle + sign
│   └── notarize.sh                        # Developer ID + notarytool + stapler
└── docs/
    ├── research.md                        # existing — DO NOT OVERWRITE
    └── cleanmymac-deep-dive.md            # this file — reference only
```

**AI-agent rules that make this work:**

1. **One module = one folder + one protocol + one test file.** The agent
   implements `LeftoverMatcher` without touching `SpaceLensScanner`.
2. **`BanishCore` has zero UI imports.** All logic is testable with
   temp-dir fixtures (`FileManager.default.createDirectory` in
   `NSTemporaryDirectory()`), never against the real `~/Library`.
3. **Every destructive operation goes through `SafetyGate`.** The agent
   cannot call `trashItem` directly from a view — it must call
   `SafetyGate.validate(candidate)` first. This is enforced by code
   review, not by convention.
4. **Prompt per module, not per app.** Example agent prompt:
   *"Implement `LeftoverMatcher` per docs/cleanmymac-deep-dive.md §2.2.2.
   Inputs: InstalledApp + [URL] Library roots. Output: [LeftoverCandidate]
   with confidence + reason. Tests: Tests/BanishCoreTests/LeftoverMatcherTests.swift
   using Fixtures/. Do not touch Views/."*
5. **SPM + XcodeGen, not hand-maintained `.pbxproj`.** `project.yml` is
   diffable; the agent edits YAML, not XML. CI runs `swift test` +
   `xcodebuild` on `macos-15-intel` (arm64 pool queues — see research.md §6).

### 4.3 Build, test, distribution

| Step | Command / tool | Notes |
|---|---|---|
| Build (dev) | `swift build` / `swift run` | Ad-hoc signed; helper won't bless without Developer ID cert. |
| Test | `swift test` | Temp-dir fixtures; never touch real Library. |
| Bundle | `Scripts/build-app.sh` → `dist/Banish.app` | Copy SPM binary into bundle, generate `AppIcon.icns`, embed entitlements. |
| Sign (release) | `codesign --deep --options runtime` with Developer ID | Hardened Runtime + entitlements. |
| Notarize | `notarytool submit --wait` → `stapler staple` | Required for Gatekeeper + `SMAppService` daemons. |
| Homebrew | Cask once notarized (`brew install --cask banish`) | Research.md §5 v0.3. |
| CI | GitHub Actions `macos-15-intel` | Same runner lesson as AutoFrame (arm64 queues). |

### 4.4 What *not* to build (stack anti-goals)

- ❌ No Electron / React Native / Flutter — native SwiftUI is the trust signal.
- ❌ No Firebase / analytics / crash reporting SDKs — "zero telemetry" is the pitch.
- ❌ No `osascript` admin prompts, no `sudo` from the app, no SIP disabling.
- ❌ No Sparkle updater until there's a notarized release to update *to*.
- ❌ No cloud sync, no accounts, no subscriptions (Banish).

---

## 5. UI/UX & Design Philosophy

### 5.1 CleanMyMac's signature design language

| Element | CleanMyMac pattern | Why it works | Banish adaptation |
|---|---|---|---|
| **Dark, vibrant, glassy** | Dark sidebar + vibrant accent (blue/purple gradients), frosted-glass cards, rounded corners, soft shadows. macOS 26 "Liquid Glass" era: translucency, depth, light refraction. | Feels premium vs. grey System Settings; signals "this is a real product". | ✅ Adopt: dark-first, glass cards, one accent colour. SwiftUI gives this nearly free (`ultraThinMaterial`, Liquid Glass on macOS 26+). |
| **Sidebar navigation** | Left sidebar: 8 modules with icons + labels; main content on the right; top search in My Tools. | Scannable; each module is a destination. | ✅ Adopt: sidebar = *Apps · Orphans · History · Settings* (Banish has 4 destinations, not 8 — simpler is better). |
| **Animated progress rings / bars** | Scan progress: circular ring filling + % + "Scanning System Junk…" captions; result tiles animate in. | Makes a 2-minute scan feel alive; sets expectations. | ✅ Adopt: ring + stage captions ("Reading app bundles…", "Matching leftovers…"). |
| **Micro-interactions** | Hover lifts, checkbox springs, tile expand/collapse, success checkmark draw, confetti-free "Freed X GB" celebration. | Delight without noise. | ✅ Adopt sparingly. No fake urgency, no red "CRITICAL" badges. |
| **Friendly, non-technical copy** | "11.3 GB of junk" not "`~/Library/Caches` (11.3 GB)"; "Your Mac is healthy" not "Health score: 87/100". Paths shown only on expand. | Non-experts can act without fear. | ✅ Adopt the *tone*, but **show the path + reason** on every candidate (Banish's trust model is the opposite of hiding paths). Friendly *and* honest. |
| **Safety messaging** | "Safety Database prevents cleaning errors" · "Review before you delete" · Trash (not permanent) · Undo in My Activity. | Directly addresses the #1 fear (over-deletion). | ✅ Adopt and *exceed*: per-item confidence + reason + Put Back history. CMM's safety is a claim; Banish's is a mechanism. |
| **Anti-patterns to avoid** | Fake urgency ("Your Mac is at risk!"), red scare badges, pre-ticked risky items, hidden permanent deletes, subscription nag screens. | The category's reputation problem (research.md §3). | ❌ Never. PureMac's "no fake urgency" is the bar. |

### 5.2 Screen-by-screen UI blueprint

#### MVP (Banish v0.1 — uninstaller with Undo)

```
┌─────────────────────────────────────────────────────────────┐
│ 1. Onboarding (first launch)                                │
│    "Banish finds everything an app left behind — and lets   │
│     you put it back."  [Grant Full Disk Access] [Skip]     │
│    FDA banner persists until granted (see §3.4).            │
├─────────────────────────────────────────────────────────────┤
│ 2. App List (default view)                                  │
│    Sidebar: Apps · Orphans (v0.2) · History · Settings     │
│    Main: search field · sort (Size/Name/Last used)         │
│    Rows: icon · name · size · "Running" badge · version    │
│    Footer: "142 apps · 38.2 GB total"                      │
├─────────────────────────────────────────────────────────────┤
│ 3. App Detail (click an app)                                │
│    Header: icon · name · version · total footprint         │
│    Groups (collapsible, each with size + count):           │
│      · App bundle (High)                                   │
│      · Application Support (High/Likely)                   │
│      · Caches · Preferences · Logs · Containers            │
│      · Launch Agents (with "will be stopped" note)         │
│    Each row: checkbox · path (monospaced, truncated)       │
│              · size · confidence badge · reason (tooltip)  │
│    Toggles: [x] Only High-confidence (default ON)          │
│             [ ] Keep my documents (user data folders)      │
│    [Quit & Uninstall]  → confirm sheet → progress → report │
├─────────────────────────────────────────────────────────────┤
│ 4. History (Put Back)                                       │
│    Table: app · date · size · items trashed · [Put Back]   │
│    Put Back restores from Trash to original path           │
│    (only if original path is now free — never overwrite)   │
├─────────────────────────────────────────────────────────────┤
│ 5. Settings                                                 │
│    FDA status · "Reveal in Finder" · confidence defaults   │
│    History location · "No networking. No telemetry."       │
└─────────────────────────────────────────────────────────────┘
```

#### Generic-cleaner MVP (if building a CleanMyMac clone — for reference)

```
1. Onboarding → FDA grant → "Scan" (Smart Care ring)
2. Smart Care results → 5 tiles (Cleanup/Protection/Performance/
   Applications/My Clutter) → expand each → untick → Run
3. Cleanup detail → grouped junk (System Junk/Mail/Trash) → Clean
4. Applications → Uninstaller / Updater / Leftovers tabs
5. Space Lens → treemap → drill → delete from map
6. Performance → Maintenance Tasks list → Run each
7. Menu Bar → tiles (Storage/Memory/CPU/Battery/Protection)
8. My Activity → history of everything cleaned
```

> **Banish note:** Build screens 1–5 of the *Banish* blueprint only.
> The generic-cleaner blueprint is included so a future agent
> understands what CMM's IA looks like — not as a build order.

### 5.3 Copywriting principles (steal these)

- **Lead with the outcome, not the mechanism:** "Freed 2.4 GB" > "Deleted 1,203 files".
- **Name the consequence:** "This app will stop running in the background" > "LaunchAgent removed".
- **Show the path, explain the reason:** "`~/Library/Caches/com.example.app` — cache for Example App (High confidence: bundle ID match)".
- **Never lie about completeness:** "Without Full Disk Access, some leftovers may be missed" > silent empty list.
- **Undo is a feature, not a footnote:** "Moved to Trash — Put Back anytime in History" on every destructive action.

---

## 6. Safety Guardrails (Avoiding "Bricking" the User's Mac)

### 6.1 Never-touch list (hard rules — enforced in `NeverTouch.swift`)

**SIP-protected (kernel-enforced; even root cannot modify):**

```
/System/**            /bin/**            /sbin/**            /usr/** (except /usr/local)
/System/Volumes/Preboot/** (dyld cache, boot policy)
/private/var/db/**    (TCC.db, DirectoryService, mDNSResponder state)
```

**System-critical (deleting breaks boot/login/network):**

```
/Library/LaunchDaemons/com.apple.*.plist   (Apple daemons)
/Library/Preferences/com.apple.*.plist      (system prefs)
~/Library/Preferences/com.apple.*.plist    (user system prefs)
/etc/**  /var/** (except /var/folders per-user temp, /var/log rotation)
/Users/Shared/**      (shared user data)
```

**User-data (never auto-delete; only via explicit "keep my documents" OFF + per-item tick):**

```
~/Documents/**  ~/Desktop/**  ~/Downloads/** (except explicit installer cleanup)
~/Library/Mail/**  ~/Library/Messages/**  ~/Library/Photos/** (Photos Library internals)
~/Library/Keychains/**  ~/.ssh/**  ~/.gnupg/**  ~/.aws/**  ~/.config/** (credentials)
~/Library/Containers/com.apple.*/**  ~/Library/Group Containers/group.com.apple.*/**
```

**App-bundle internals (never modify signed bundles):**

```
*.app/Contents/**  (except trashing the whole bundle as one item)
*.photoslibrary/**  *.mailbundle/**  *.bundle/** (atomic — Trash whole or not at all)
```

**Structural rules:**

- **Symlink escape:** resolve `resolvingSymlinksInPath()` on every candidate;
  if the resolved path is outside the allowlist (§2.2.1), reject it.
  (Pearcleaner's orphan bugs came from skipping this.)
- **Group containers:** if another *installed* app shares the
  `<teamid>.<group>` prefix, never offer that Group Container for removal.
- **Generic names:** never match on bare words (`App`, `Data`, `Media`,
  `Helper`, `Cache`) — require a bundle ID or vendor+app pair.
- **Archives ≠ cache:** `~/Library/Developer/Xcode/Archives/` is never
  auto-selected (irreplaceable dSYMs, §2.1.1).
- **Backups ≠ junk:** `MobileSync/Backup/`, Time Machine backups, and
  `~/Library/Application Support/MobileSync/` are never auto-selected.

### 6.2 In-use files, confirmations, Trash vs permanent deletion

| Situation | Safe handling |
|---|---|
| **App is running** | Prompt: "Example App is running. Quit it to uninstall?" → `NSWorkspace.terminate` → wait for exit → proceed. Never delete a running app's bundle. |
| **LaunchAgent is loaded** | `launchctl bootout gui/<uid>/<label>` *before* trashing the plist, so it doesn't respawn. Verify with `launchctl list`. |
| **File is locked / in use** | Skip it, report it ("3 files couldn't be moved — app still running"), never force-delete with `rm -f`. |
| **User confirmation** | Grouped review screen (sizes + confidence + reasons) → explicit **Uninstall** button → confirm sheet for >1 GB or any Review-confidence item. No "Clean All" without review. |
| **Trash vs permanent** | **Always `FileManager.trashItem`** (Finder Trash, Put Back works). Record `{original, trashed, date, size}` in `history.json`. **Never `removeItem` / `rm -rf`** except inside the Shredder (which Banish doesn't ship). |
| **Put Back** | Move from Trash back to original *only if* original path no longer exists. Never overwrite. If occupied, report and let the user decide. |
| **Empty Trash** | Only on explicit user action ("Empty Trash" button with count + size). Never auto-empty after uninstall. |
| **System-level items** | Privileged helper (§3.3) or hand off to Terminal/`brew`. Never silently fail — report "needs admin" with instructions. |
| **Dry run** | Every scan is read-only until the user ticks + confirms. Scanning must never modify anything. |

### 6.3 Testing safety (how the building agent proves it)

- **Fixtures, not real Library:** every test builds a fake `~/Library`
  tree in `NSTemporaryDirectory()` with known apps + leftovers + symlinks
  + group containers, then asserts the matcher + SafetyGate output.
- **Property tests:** for any random fixture, `SafetyGate` must never
  approve a path outside the allowlist, never approve `com.apple.*`,
  never approve a symlink escape. (Fuzz the matcher.)
- **Regression catalogue:** Pearcleaner's open bugs (orphan flagging
  installed apps, uninstalling one app trashing unrelated prefs) are
  the test cases. If a test doesn't cover a known Pearcleaner bug,
  it isn't done.
- **Manual QA checklist:** uninstall a real app (e.g. a free Electron
  app) → verify bundle + all Library items trashed → verify app gone
  from Launchpad → verify Put Back restores → verify no `com.apple.*`
  touched → verify FDA-off banner appears when FDA is revoked.

---

## Appendix A. Banish Relevance Map — Adopt / Adapt / Reject

| CleanMyMac module / feature | Banish decision | Rationale |
|---|---|---|
| **Applications → Uninstaller** | ✅ **Adopt** (core) | Direct competitor; beat it on confidence + Put Back. |
| **Applications → File Leftovers (orphans)** | ✅ **Adopt** (v0.2) | Table stakes in 2026; ship with strict verification. |
| **Applications → Reset App** | ✅ **Adapt** (v0.2) | Cheap, useful, on-brand ("fix a broken app"). |
| **Space Lens (scanner + treemap)** | ✅ **Adopt scanner** (v0.3), adapt UI | Best "where did it go?" answer; reusable pipeline (§2.4). |
| **Menu Bar → Storage + Trash watcher** | ✅ **Adapt** (v0.3) | Retention + sentinel; skip CPU/RAM/battery commodity monitors. |
| **My Activity → History** | ✅ **Adopt** (v0.1) | Banish's History + Put Back *is* this, done right. |
| **Smart Care (scan-then-review pattern)** | ✅ **Adapt pattern** | Chain checks → tiles → review → Run. Different checks (apps/orphans/FDA). |
| **Performance → Background Items audit** | ⚠️ **Adapt** (v0.3) | macOS 27 differentiator; read-only list + disable. |
| **Performance → Login Items** | ⚠️ **Adapt** (v0.3) | Same as above; via `SMAppService`. |
| **Cleanup → System Junk / Mail / Trash** | ❌ **Reject** | Red ocean (PureMac/Mole own it); README non-goal. |
| **My Clutter → Duplicates / Similar Images / Large & Old** | ❌ **Reject** | Red ocean + privacy risk; README non-goal. |
| **Protection → Malware / Privacy / App Permissions** | ❌ **Reject** | Liability, no trust upside; README non-goal. |
| **Performance → Maintenance Tasks (DNS/Spotlight/purgeable/RAM/…)** | ❌ **Reject** (except `bootout`) | `sudo` UX + snake oil (RAM); README non-goal. |
| **Applications → Updater (Sparkle)** | ❌ **Reject** | Non-goal; Sparkle is a separate product. |
| **Cloud Cleanup** | ❌ **Reject** | OAuth/cloud product; never touch iCloud contents. |
| **Shredder** | ❌ **Reject** | Permanent delete contradicts Trash+Undo. |
| **Menu Bar → CPU/RAM/Battery/Network/Devices** | ❌ **Reject** | Commodity (Activity Monitor/iStat); dilutes story. |
| **Install receipts (`pkgutil`)** | ⚠️ **Adapt** (v0.3+) | Only DiskSift does this; cheap differentiator. |

---

## Appendix B. Coordination — How Not to Conflict With the Building Agent

This doc was written *while another agent builds Banish*. To keep the
two workstreams merge-clean:

1. **This file is the only file this research session touches.**
   No edits to `README.md`, `docs/research.md`, `.gitignore`, or `LICENSE`.
   No new `Sources/`, `Package.swift`, `project.yml`, or Xcode project.
2. **Building agent owns:** `Package.swift`, `project.yml`, `Sources/`,
   `Tests/`, `Scripts/`, `dist/`. Research agent owns: `docs/*.md` research
   files only. If both need `docs/`, use distinct filenames
   (`research.md` vs `cleanmymac-deep-dive.md`) — never edit each other's file.
3. **If the building agent needs a change to this doc** (e.g. a path is
   wrong), it should open an issue / leave a comment rather than
   rewriting the doc mid-build. Research docs are append-mostly.
4. **Branch discipline:** this session works on its assigned branch only
   (`arena/92301aa6-banish`). Do not create, rename, or push to other
   branches. The building agent works on its own branch/session.
5. **No generated artifacts in Git:** `dist/`, `.build/`, `*.app` bundles,
   and scan fixtures with real user data stay out of the repo
   (`.gitignore` already covers `.build/`, `.swiftpm/`, `dist/`).

---

## Appendix C. Quick-Reference Checklists for an AI Coding Agent

### C.1 Before writing any deletion code

- [ ] Is the path inside the §2.2.1 allowlist? (If no → reject.)
- [ ] Does it resolve (after symlinks) to inside the allowlist? (If no → reject.)
- [ ] Is it `com.apple.*` or a shared group container? (If yes → reject.)
- [ ] Does it have a confidence + reason? (If no → don't show it.)
- [ ] Is the owning app quit + its LaunchAgents booted out?
- [ ] Am I using `trashItem` (not `removeItem`) + recording history?
- [ ] Did `SafetyGate.validate()` approve it? (Views never call `trashItem` directly.)

### C.2 Before writing any scanner code

- [ ] Background `Task`, never main thread. Progress via `AsyncStream`, throttled ~50 ms.
- [ ] `getattrlistbulk` (or `FileManager.enumerator` for MVP) + allocated size.
- [ ] Hard-link dedup by `(st_dev, st_ino)`; no symlink follow; no volume cross.
- [ ] Unreadable folders marked *incomplete*, never empty. FDA-off banner if needed.
- [ ] Cancellation stops scheduling; in-flight `readdir` allowed to return.
- [ ] Packages (`.app`, `.photoslibrary`) are atomic tiles.

### C.3 Before writing any privileged code

- [ ] Do I actually need root? (If no → don't ship a helper.)
- [ ] `SMAppService` (not `SMJobBless`, not `osascript`, not setuid).
- [ ] Helper validates caller signature on every XPC request; typed ops only.
- [ ] App is Developer ID signed + notarized (else helper won't bless).
- [ ] Every helper path validated against the allowlist + symlink check.

### C.4 Before shipping any UI

- [ ] Every destructive action shows path + size + confidence + reason.
- [ ] Only High-confidence preselected; Review items greyed with explanation.
- [ ] "Moved to Trash — Put Back in History" on every removal report.
- [ ] FDA-off state names which results are incomplete (never fake "clean").
- [ ] No fake urgency, no red scare badges, no pre-ticked risky items.

---

## 8. Sources

**Primary (MacPaw official):**

- MacPaw Support KB — *Explore feature differences in CleanMyMac editions*
  (MacPaw Store vs Setapp vs App Store matrix, Oct 2026):
  https://macpaw.com/support/cleanmymac/knowledgebase/missing-features
- MacPaw Support KB — *Run Smart Care to clean, protect and optimize your Mac*:
  https://macpaw.com/support/cleanmymac/knowledgebase/smart-care
- MacPaw Support KB — *Use the CleanMyMac Menu for Mac insights*
  (Health/Protection/Storage/Memory/Battery/CPU/Network/Devices monitors):
  https://macpaw.com/support/cleanmymac/knowledgebase/cleanmymac-menu
- MacPaw Support KB — *About Moonlock Engine in CleanMyMac X*:
  https://macpaw.com/support/cleanmymac-x/knowledgebase/moonlock-engine
- MacPaw Store — *Choose the right CleanMyMac subscription plan* (pricing):
  https://macpaw.com/store/cleanmymac
- MacPaw Blog — *CleanMyMac vs CleanMyMac X: differences you need to know*:
  https://cleanmymac.com/blog/cleanmymac-vs-cleanmymac-x
- MacPaw — *How to remove junk files on macOS* (cache/log/Xcode paths):
  https://macpaw.com/how-to/delete-junk-files-on-mac
- MacPaw Insights — *What's eating your Mac's storage? Data from 9.5M cleanups*:
  https://macpaw.com/insights/mac-storage-junk-explained

**Independent reviews & analysis (2026):**

- Nektony — *CleanMyMac Review 2026: Is It Safe and Worth It?* (modules, Moonlock, EICAR):
  https://nektony.com/reviews/cleanmymac-review
- The High Tech Society — *CleanMyMac Review 2026: Is It Worth It?*:
  https://thehightechsociety.com/cleanmymac-review/
- CleanMyMac Blog — *CleanMyMac review: Is it still worth it in 2026?* (pricing, editions):
  https://cleanmymac.com/blog/cleanmymac-review
- Macworld — *Best Mac Cleaner Software 2026*:
  https://www.macworld.com/article/673271/best-mac-cleaner-tested-compared.html
- PCMag — *CleanMyMac Review* (Shredder, Space Lens, EICAR):
  https://www.pcmag.com/reviews/cleanmymac
- Qiffe — *CleanMyMac Alternative for Mac: What to Use in 2026*:
  https://qiffe.com/guides/cleanmymac-alternative/

**macOS mechanics & security:**

- Daniel Cosenza — *Migrating Legacy SMJobBless Helpers to SMAppService on macOS*
  (SMJobBless contract, SMAppService constraints, notarization):
  https://danielcosenza.com/posts/mac-smjobbless-privileged-helper-lifecycle/
- The Evil Bit — *macOS Service Management - The SMAppService API*:
  https://theevilbit.github.io/posts/smappservice/
- Apple Developer Forums — *Struggling with SMJobBless in a sandboxed app*
  (sandbox daemon caveat, macOS 14.2+):
  https://developer.apple.com/forums/thread/707026
- CleanerMac — *How to Flush DNS Cache on Mac (All Versions)*:
  https://cleanermac.app/flush-dns-cache-mac
- Clean with Crumb — *Terminal vs GUI: Best Way to Clear macOS Cache in 2026*:
  https://cleanwithcrumb.com/blog/clear-mac-cache-terminal-vs-app/
- AlexTKDev — *How to clean Xcode caches safely on Mac* (DerivedData paths):
  https://alextkdev.github.io/MacOSCleaner/guides/clean-xcode-caches-mac.html
- Purge — *Is it safe to delete Xcode DerivedData?*:
  https://purgemac.com/guides/xcode-deriveddata-storage/

**Space Lens / disk visualizer engineering:**

- Pearcleaner PR #622 — *Space Lens disk usage map* (treemap/sunburst, protected paths):
  https://github.com/alienator88/Pearcleaner/pull/622
- MacDirStat (phalladar) — *Free, open-source disk space analyzer for macOS*
  (getattrlistbulk pipeline, squarified treemap, Canvas):
  https://github.com/phalladar/MacDirStat
- DiskSeer (ulrichheringer) — *macOS disk space visualizer* (scanner benchmarks, SafetyPolicy):
  https://github.com/ulrichheringer/disk-seer
- DiskBloom (vcdx71) — *Modern native macOS SwiftUI storage visualizer*:
  https://github.com/vcdx71/DiskBloom
- Glasswipe Issue #13 — *How should Space Lens visualise disk usage?* (squarified treemap decision):
  https://github.com/devendra-nationalwala/glasswipe/issues/13

**Existing repo research (do not duplicate):**

- [`docs/research.md`](#market-and-technical-research) — Banish market & technical brief
  (paid/free landscape, Pearcleaner vacuum, trust wedge, leftover
  allowlist, matching rules, distribution). This doc *extends* it with
  CleanMyMac-specific depth; it does not replace it.

---

*End of CleanMyMac deep-dive. For Banish product decisions, start at
[`research.md` §4–5](#market-and-technical-research) and Appendix A above. For implementation,
start at §2.2 (uninstaller), §3.4 (FDA), §4.2 (project structure), and §6
(safety).*

---

## Supplemental cleaner PRD

*Research snapshot: December 18, 2026. Adapted from the supplied CleanMyMac Technical Breakdown and macOS Cleaner PRD. This is an alternative product concept, not a Banish scope change. MacPaw does not disclose its full scanner or safety database; candidate paths and design recommendations are not claims about proprietary behavior.*

### Product and feature decisions

The proposed standalone cleaner helps users understand disk usage and review a narrowly tested set of user-cache rules. Its MVP is folder selection, a cancellable read-only storage scanner, a visual map and sortable list, a review step with explanations and exclusions, and Trash-only execution with a success/skip/failure report. App inventory is initially read-only. Finder reveal, accessibility and local history support that workflow. Menu-bar storage and memory pressure are optional follow-ons. Banish instead ships app attribution, uninstall and Put Back first; general cleanup remains out of scope.

### Filesystem and maintenance guidance

Treat discovery, access, classification, ownership, safety and explicit user intent as separate gates. `~/Downloads` installers are personal files, not junk; do not mount disk images just to classify them. Exclude device backups, Xcode archives, cloud placeholders, shared data and active databases from automatic cleanup. Never thin a signed binary or remove its language resources. Refer managed, driver, VPN and system-extension installations to supported vendor uninstallers. macOS manages purgeable space; do not fill a disk with dummy files. Spotlight rebuilding is a troubleshooting operation; modern filesystem repair belongs in Disk Utility First Aid. Third-party background-item management has no universal public API: prefer System Settings rather than bulk unloading jobs. When a supported subprocess is genuinely needed, pass arguments without a shell and handle timeout, cancellation and exit status.

### Scanner and implementation blueprint

Use SwiftUI with AppKit bridges (`NSOpenPanel`, `NSWorkspace`), Foundation metadata APIs and targeted POSIX calls. For the alternate cleaner, a macOS 13 baseline was proposed; Banish must verify its own minimum OS. Enumerate off the main actor with bounded concurrency, avoid symlink and mount traversal, deduplicate hard links by volume/file identity, and keep logical and allocated size separate. Batch UI snapshots rather than publishing every entry; show partial coverage and unknown totals. Use Swift Charts for conventional metrics and Canvas for custom maps. For large trees, cap memory by keeping summaries and loading detail on drill-down.

Organize discovery, classifier, policy, planner, executor and local recorder as distinct testable components. Local rules may select a known root and validated relative path, not executable commands or arbitrary absolute paths. Invalidate stale plans on rescans. Build read-only scanning first, then tested cache rules and explicit Trash confirmation; add visualization, inventory and optional monitoring afterward.

### Permissions, UX, and release gates

Ship direct with Developer ID signing and notarization, without a privileged helper in the MVP. App Sandbox, TCC, SIP, filesystem permissions and code signing are distinct controls. For a sandboxed folder workflow, use user-selected access and security-scoped bookmarks where needed. Request Full Disk Access only when a blocked feature warrants it. If a future signed helper is approved, use narrow typed XPC operations, validate the actual peer, and authorize each sensitive operation separately from daemon registration.

Flow: **Welcome → Overview → Scan configuration → Scanning → Review → Confirmation → Report**. Add a Space Explorer with breadcrumbs, Finder reveal and partial-result labels, plus read-only Applications and Settings. Use indeterminate progress when total work is unknown, native keyboard navigation, VoiceOver and Reduced Motion. Say “Moved an estimated 4 GB to Trash,” not “Freed 4 GB.” No fabricated health scores or urgency.

Block release if scans mutate data, privacy denials break basic use, stale items or symlinks escape the allowlist, Trash failures fall back to permanent deletion, or partial results are hidden. Test permission denial, swapped parents/items, mount changes, Unicode paths, sparse files, external volumes and interruption. URL-based Trash has residual race considerations: exclude categories whose safety cannot be established. No shredder, unsupported recovery claims, automatic Trash emptying, or security-control bypasses.

**Supplemental sources:** [MacPaw Smart Care](https://macpaw.com/support/cleanmymac/knowledgebase/smart-care) · [MacPaw edition limits](https://macpaw.com/support/cleanmymac/knowledgebase/missing-features) · [Apple sandbox file access](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox) · [Apple SIP](https://support.apple.com/en-us/102149) · [Apple Spotlight rebuild](https://support.apple.com/en-us/102321) · [Apple Disk Utility First Aid](https://support.apple.com/en-us/102611).
