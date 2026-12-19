import Testing
import Foundation
@testable import BanishCore

private func makeFixtureHome() throws -> URL {
    let home = FileManager.default.temporaryDirectory
        .resolvingSymlinksInPath()
        .appendingPathComponent(UUID().uuidString)

    try FileManager.default.createDirectory(
        at: home,
        withIntermediateDirectories: true
    )

    return home
}

private func makePolicy(home: URL) -> PathPolicy {
    PathPolicy(
        home: home,
        applicationRoots: [
            home.appendingPathComponent("Applications")
        ]
    )
}

private func cleanUp(_ home: URL) {
    // Test fixtures only. Never used by the production executor.
    try? FileManager.default.removeItem(at: home)
}

@Suite("BanishCore safety")
struct BanishCoreTests {

    @Test("Exact bundle-ID cache is high confidence and preselectable")
    func exactCacheIsPreselectable() {
        let result = Matcher.classify(
            filename: "org.example.editor",
            bundleID: "org.example.editor",
            appName: "Example Editor",
            category: .cache
        )

        #expect(result?.confidence == .high)
        #expect(result?.eligibility == .standard)
    }

    @Test("Exact Application Support match requires manual review")
    func potentialUserDataIsManual() {
        let result = Matcher.classify(
            filename: "org.example.editor",
            bundleID: "org.example.editor",
            appName: "Example Editor",
            category: .support
        )

        #expect(result?.confidence == .high)
        #expect(result?.eligibility == .manual)
    }

    @Test("Application-name match is never preselected")
    func nameMatchIsNotAutomaticallySelected() {
        let result = Matcher.classify(
            filename: "Example Editor",
            bundleID: "org.example.editor",
            appName: "Example Editor",
            category: .support
        )

        #expect(result?.confidence == .likely)
        #expect(result?.eligibility == .manual)
    }

    @Test("Suffix similarity alone does not match")
    func suffixSimilarityDoesNotMatch() {
        let result = Matcher.classify(
            filename: "org.example.editor.unrelated",
            bundleID: "org.example.editor",
            appName: "Example Editor",
            category: .cache
        )

        #expect(result == nil)
    }

    @Test("Apple bundle identifiers are rejected")
    func appleIdentifiersAreRejected() {
        let policy = makePolicy(home: URL(fileURLWithPath: "/tmp"))

        #expect(!policy.permittedBundleID("com.apple.Safari"))
        #expect(!policy.permittedBundleID("COM.APPLE.Finder"))
    }

    @Test("Banish protects its own identifier")
    func banishProtectsItself() {
        let policy = makePolicy(home: URL(fileURLWithPath: "/tmp"))

        #expect(!policy.permittedBundleID("com.sollama123.Banish"))
    }

    @Test("Unverified group containers are blocked")
    func unverifiedGroupsAreBlocked() {
        let result = Matcher.classify(
            filename: "group.org.example.editor",
            bundleID: "org.example.editor",
            appName: "Example Editor",
            category: .groups
        )

        #expect(result?.eligibility == .blocked)
    }

    @Test("Generic names are rejected")
    func genericNamesAreRejected() {
        #expect(
            Matcher.classify(
                filename: "Data",
                bundleID: "org.example.editor",
                appName: "Data",
                category: .support
            ) == nil
        )
    }

    @Test("Documents are never an authorized root")
    func documentsAreNeverAuthorized() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let policy = makePolicy(home: home)
        let url = home.appendingPathComponent(
            "Documents/org.example.editor"
        )

        #expect(throws: (any Error).self) {
            try policy.authorizedRoot(
                for: url,
                category: .cache,
                bundleID: "org.example.editor"
            )
        }
    }

    @Test("Parent prefix does not escape the allowlist")
    func parentPrefixDoesNotEscapeAllowlist() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let policy = makePolicy(home: home)
        let url = home.appendingPathComponent(
            "Library/Caches-Other/org.example.editor"
        )

        #expect(throws: (any Error).self) {
            try policy.authorizedRoot(
                for: url,
                category: .cache,
                bundleID: "org.example.editor"
            )
        }
    }

    @Test("Symlinked candidates are rejected and their target untouched")
    func symlinkCandidateRejected() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let target = home.appendingPathComponent("private-data")
        let link = home.appendingPathComponent("link")

        try Data("keep".utf8).write(to: target)

        try FileManager.default.createSymbolicLink(
            at: link,
            withDestinationURL: target
        )

        #expect(throws: (any Error).self) {
            try FileSafety.identity(link)
        }

        #expect(try Data(contentsOf: target) == Data("keep".utf8))
    }

    @Test("Symlinked ancestors are rejected")
    func symlinkAncestorRejected() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let real = home.appendingPathComponent("real")
        let alias = home.appendingPathComponent("alias")

        try FileManager.default.createDirectory(
            at: real,
            withIntermediateDirectories: false
        )

        try FileManager.default.createSymbolicLink(
            at: alias,
            withDestinationURL: real
        )

        #expect(throws: (any Error).self) {
            try FileSafety.verifyAncestors(
                of: alias.appendingPathComponent("data")
            )
        }
    }

    @Test("Restore refuses an occupied destination")
    func occupiedRestoreDestinationRejected() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let url = home.appendingPathComponent("occupied")

        try Data("existing".utf8).write(to: url)

        #expect(throws: BanishError.self) {
            try FileSafety.verifyVacant(url)
        }

        #expect(try Data(contentsOf: url) == Data("existing".utf8))
    }

    @Test("A replaced file has a different identity")
    func replacementChangesIdentity() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let file = home.appendingPathComponent("file")
        let replacement = home.appendingPathComponent("replacement")

        try Data("before".utf8).write(to: file)
        try Data("replacement".utf8).write(to: replacement)

        let original = try FileSafety.identity(file)

        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(
            at: replacement,
            to: file
        )

        let changed = try FileSafety.identity(file)

        #expect(!original.sameObject(as: changed))
    }

    @Test("Planner removes overlapping parent and child candidates")
    func plannerRemovesParentChildOverlap() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let parent = home.appendingPathComponent("parent")
        let child = parent.appendingPathComponent("child")

        try FileManager.default.createDirectory(
            at: parent,
            withIntermediateDirectories: false
        )

        try Data("content".utf8).write(to: child)

        let root = try FileSafety.identity(home)

        let candidates = try [parent, child].map { url in
            Candidate(
                url: url,
                category: .cache,
                confidence: .high,
                eligibility: .standard,
                reason: "Fixture",
                bytes: 1,
                identity: try FileSafety.identity(url),
                rootIdentity: root,
                bundleID: "org.example.editor",
                appURL: home.appendingPathComponent("Example.app")
            )
        }

        let result = RemovalPlanner.make(
            candidates: candidates,
            selection: Set(candidates.map(\.id))
        )

        #expect(result.count == 1)
        #expect(result.first?.url.path == parent.path)
    }

    @Test("Size measurement counts hard-linked files once")
    func sizeMeasurementCountsHardLinksOnce() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let folder = home.appendingPathComponent("bundle")
        try FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: false
        )

        let original = folder.appendingPathComponent("original.dat")
        try Data(count: 64_000).write(to: original)

        try FileManager.default.linkItem(
            at: original,
            to: folder.appendingPathComponent("alias.dat")
        )

        let size = try SizeCalculator.measure(folder)

        #expect(size >= 64_000)
        #expect(size < 128_000)
    }

    @Test("Size measurement reports nothing for an unreadable root")
    func sizeMeasurementRejectsUnreadableRoot() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        #expect(throws: (any Error).self) {
            try SizeCalculator.measure(
                home.appendingPathComponent("does-not-exist")
            )
        }
    }

    @Test("Blocked items are excluded even when selected")
    func blockedItemsExcludedEvenWhenSelected() throws {
        let home = try makeFixtureHome()
        defer { cleanUp(home) }

        let identity = try FileSafety.identity(home)

        let candidate = Candidate(
            url: home,
            category: .groups,
            confidence: .high,
            eligibility: .blocked,
            reason: "Shared container",
            bytes: nil,
            identity: identity,
            rootIdentity: identity,
            bundleID: "org.example.editor",
            appURL: home
        )

        let result = RemovalPlanner.make(
            candidates: [candidate],
            selection: [candidate.id]
        )

        #expect(result.isEmpty)
    }
}
private func makeHome() throws -> URL {
    // URL.resolvingSymlinksInPath leaves /var alone; realpath gives /private/var,
    // which FileSafety.verifyAncestors requires (no symlinked ancestors).
    let base = FileManager.default.temporaryDirectory
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard realpath(base.path, &buffer) != nil else {
        throw BanishError.unavailable("No temporary directory.")
    }

    let home = URL(fileURLWithPath: String(cString: buffer))
        .appendingPathComponent(UUID().uuidString)

    try FileManager.default.createDirectory(
        at: home,
        withIntermediateDirectories: true
    )

    return home
}

private func makePolicy(_ home: URL) -> PathPolicy {
    PathPolicy(
        home: home,
        applicationRoots: [home.appendingPathComponent("Applications")]
    )
}

private func removeHome(_ home: URL) {
    try? FileManager.default.removeItem(at: home)
}

private func write(_ bytes: Int, to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try Data(count: bytes).write(to: url)
}

private func makeCandidate(
    _ url: URL,
    category: BanishCore.Category,
    policy: PathPolicy,
    eligibility: Eligibility = .manual,
    source: ScanSource
) throws -> Candidate {
    let cleanup = CleanupPolicy(policy: policy)
    let root = try cleanup.authorizedRoot(for: url, category: category)

    return Candidate(
        url: url,
        category: category,
        confidence: .high,
        eligibility: eligibility,
        reason: "Fixture",
        bytes: try? SizeCalculator.measure(url),
        identity: try FileSafety.identity(url),
        rootIdentity: try FileSafety.identity(root),
        bundleID: url.lastPathComponent,
        appURL: url,
        source: source
    )
}

private struct FakeTrash: TrashOperating {
    let directory: URL

    func trash(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        let destination = directory.appendingPathComponent(
            UUID().uuidString + "-" + url.lastPathComponent
        )

        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

@Suite("Banish cleanup safety")
struct CleanupTests {

    // MARK: - CleanupPolicy

    @Test("Cleanup policy accepts immediate cache children and log subfolders")
    func cleanupRootsAcceptExpectedDepths() throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let cleanup = CleanupPolicy(policy: makePolicy(home))
        let library = home.appendingPathComponent("Library")

        let cache = try cleanup.authorizedRoot(
            for: library.appendingPathComponent("Caches/org.example.editor"),
            category: .cache
        )
        #expect(cache.lastPathComponent == "Caches")

        let nestedLog = try cleanup.authorizedRoot(
            for: library.appendingPathComponent("Logs/org.example.editor/extra"),
            category: .logs
        )
        #expect(nestedLog.lastPathComponent == "Logs")

        let byHost = try cleanup.authorizedRoot(
            for: library.appendingPathComponent(
                "Preferences/ByHost/org.example.editor.ABC.plist"
            ),
            category: .preferences
        )
        #expect(byHost.lastPathComponent == "ByHost")
    }

    @Test("Cleanup policy rejects roots, deep paths, protected names, containers")
    func cleanupRootsRejectEverythingElse() throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let cleanup = CleanupPolicy(policy: makePolicy(home))
        let library = home.appendingPathComponent("Library")

        let rejected: [(URL, BanishCore.Category)] = [
            (library.appendingPathComponent("Caches"), .cache),
            (library.appendingPathComponent("Logs/a/b/c"), .logs),
            (home.appendingPathComponent("Documents/a"), .cache),
            (library.appendingPathComponent("Caches/com.apple.Safari"), .cache),
            (library.appendingPathComponent("Caches/Banish"), .cache),
            (library.appendingPathComponent("Caches/com.sollama123.Banish"), .cache),
            (library.appendingPathComponent("Containers/org.example.editor"), .cache),
            (library.appendingPathComponent("Containers/org.example.editor"), .containers),
            (library.appendingPathComponent("Group Containers/group.org.example.editor"), .groups),
            (library.appendingPathComponent("LaunchAgents/org.example.editor.plist"), .launchAgents),
            (library.appendingPathComponent("Preferences/org.example.editor"), .preferences),
            (library.appendingPathComponent("Saved Application State/org.example.editor"), .savedState)
        ]

        for (url, category) in rejected {
            #expect(throws: (any Error).self) {
                try cleanup.authorizedRoot(for: url, category: category)
            }
        }
    }

    @Test("Cleanup validation rejects symlinks and directories containing symlinks")
    func cleanupValidationRejectsSymlinks() throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let policy = makePolicy(home)
        let cleanup = CleanupPolicy(policy: policy)
        let caches = home.appendingPathComponent("Library/Caches")
        let target = home.appendingPathComponent("outside-data")

        try write(32, to: target)
        try FileManager.default.createDirectory(
            at: caches,
            withIntermediateDirectories: true
        )

        // A symlink directly inside Caches.
        let link = caches.appendingPathComponent("org.example.link")
        try FileManager.default.createSymbolicLink(
            at: link,
            withDestinationURL: target
        )

        let linkCandidate = Candidate(
            url: link,
            category: .cache,
            confidence: .high,
            eligibility: .manual,
            reason: "Fixture",
            bytes: nil,
            identity: try FileSafety.identity(target),
            rootIdentity: try FileSafety.identity(caches),
            bundleID: link.lastPathComponent,
            appURL: link,
            source: .junk
        )

        #expect(throws: (any Error).self) {
            try cleanup.validate(linkCandidate)
        }

        // A folder that contains a symlink deeper in its subtree.
        let folder = caches.appendingPathComponent("org.example.folder")
        let nested = folder.appendingPathComponent("nested")
        try FileManager.default.createDirectory(
            at: nested,
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(
            at: nested.appendingPathComponent("escape"),
            withDestinationURL: target
        )

        let folderCandidate = try makeCandidate(
            folder,
            category: .cache,
            policy: policy,
            source: .junk
        )

        #expect(throws: (any Error).self) {
            try cleanup.validate(folderCandidate)
        }
    }

    @Test("Cleanup validation accepts a plain cache folder")
    func cleanupValidationAcceptsPlainFolder() throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let policy = makePolicy(home)
        let cleanup = CleanupPolicy(policy: policy)
        let folder = home.appendingPathComponent("Library/Caches/org.example.editor")

        try write(120, to: folder.appendingPathComponent("data.bin"))

        let candidate = try makeCandidate(
            folder,
            category: .cache,
            policy: policy,
            source: .junk
        )

        try cleanup.validate(candidate)
    }

    // MARK: - Matcher

    @Test("Launch agent plist matches exactly or by bundle-ID prefix")
    func launchAgentMatching() {
        let exact = Matcher.classify(
            filename: "org.example.editor.plist",
            bundleID: "org.example.editor",
            appName: "Example Editor",
            category: .launchAgents
        )
        #expect(exact?.confidence == .high)
        #expect(exact?.eligibility == .manual)

        let helper = Matcher.classify(
            filename: "org.example.editor.helper.plist",
            bundleID: "org.example.editor",
            appName: "Example Editor",
            category: .launchAgents
        )
        #expect(helper?.confidence == .likely)
        #expect(helper?.eligibility == .manual)

        #expect(
            Matcher.classify(
                filename: "org.example.other.plist",
                bundleID: "org.example.editor",
                appName: "Example Editor",
                category: .launchAgents
            ) == nil
        )
    }

    @Test("ByHost preference plists are manual matches")
    func byHostPreferenceMatching() {
        let match = Matcher.classify(
            filename: "org.example.editor.ABC123.plist",
            bundleID: "org.example.editor",
            appName: "Example Editor",
            category: .preferences
        )

        #expect(match?.confidence == .likely)
        #expect(match?.eligibility == .manual)
    }

    // MARK: - JunkScanner

    @Test("Junk Cleanup offers caches and logs, never preselected, skipping Apple and Banish")
    func junkScannerBasics() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let library = home.appendingPathComponent("Library")

        try write(400, to: library.appendingPathComponent("Caches/org.example.editor/blob"))
        try write(300, to: library.appendingPathComponent("Logs/org.example.editor/log.txt"))
        try write(100, to: library.appendingPathComponent("Caches/com.apple.Safari/data"))
        try write(100, to: library.appendingPathComponent("Caches/Banish/data"))
        try write(100, to: library.appendingPathComponent("Caches/com.sollama123.Banish/data"))
        try write(100, to: library.appendingPathComponent("Caches/org.example.mystery/data"))
        try write(100, to: home.appendingPathComponent("Downloads/installer.pkg"))

        let result = await JunkScanner(policy: makePolicy(home)).scan(
            installedBundleIDs: ["org.example.editor"],
            runningBundleIDs: []
        )

        let names = Set(result.candidates.map { $0.url.lastPathComponent })

        #expect(names.contains("org.example.editor"))
        #expect(!names.contains("com.apple.Safari"))
        #expect(!names.contains("Banish"))
        #expect(!names.contains("com.sollama123.Banish"))
        #expect(!result.candidates.contains { $0.url.path.contains("/Downloads/") })

        for candidate in result.candidates {
            #expect(candidate.eligibility == .manual)
            #expect(!candidate.preselected)
            #expect(candidate.source == .junk)
        }

        let installedCache = result.candidates.first {
            $0.category == .cache &&
            $0.url.lastPathComponent == "org.example.editor"
        }
        #expect(installedCache?.confidence == .high)

        let mystery = result.candidates.first {
            $0.url.lastPathComponent == "org.example.mystery"
        }
        #expect(mystery?.confidence == .likely)

        let logs = result.candidates.first { $0.category == .logs }
        #expect(logs?.url.lastPathComponent == "org.example.editor")
    }

    @Test("Junk Cleanup blocks items whose app is running")
    func junkScannerBlocksRunningApps() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        try write(
            200,
            to: home.appendingPathComponent("Library/Caches/org.example.editor/blob")
        )

        let result = await JunkScanner(policy: makePolicy(home)).scan(
            installedBundleIDs: ["org.example.editor"],
            runningBundleIDs: ["org.example.editor"]
        )

        let item = result.candidates.first {
            $0.url.lastPathComponent == "org.example.editor"
        }

        #expect(item?.eligibility == .blocked)
    }

    // MARK: - OrphanScanner

    @Test("Orphan scan offers only history-recorded identifiers and blocks unknown ones")
    func orphanScannerAttribution() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let library = home.appendingPathComponent("Library")

        try write(500, to: library.appendingPathComponent("Caches/org.example.removed/blob"))
        try write(500, to: library.appendingPathComponent("Caches/org.example.installed/blob"))
        try write(500, to: library.appendingPathComponent("Caches/org.example.mystery/blob"))
        try write(500, to: library.appendingPathComponent("Caches/com.apple.thing/blob"))
        try write(500, to: library.appendingPathComponent("Containers/org.example.removed/blob"))
        try write(500, to: library.appendingPathComponent("Preferences/org.example.removed.plist"))
        try write(500, to: library.appendingPathComponent("Application Support/org.example.removed/data"))
        try write(500, to: library.appendingPathComponent("Application Support/org.example.unrecorded/data"))

        let result = await OrphanScanner(policy: makePolicy(home)).scan(
            installedBundleIDs: ["org.example.installed"],
            frozenBundleIDs: ["org.example.removed": "Removed App"],
            inventoryComplete: true
        )

        let paths = Set(result.candidates.map { $0.url.path })

        #expect(!paths.contains { $0.contains("org.example.installed") })
        #expect(!paths.contains { $0.contains("com.apple.thing") })
        #expect(!paths.contains { $0.contains("/Containers/") })
        #expect(!paths.contains { $0.contains("org.example.unrecorded") })

        let removed = result.candidates.filter {
            $0.url.path.contains("org.example.removed")
        }

        #expect(removed.count == 3)
        #expect(removed.allSatisfy { $0.eligibility == .manual })
        #expect(removed.allSatisfy { $0.confidence == .high })
        #expect(removed.allSatisfy { $0.source == .orphan })
        #expect(removed.allSatisfy { !$0.preselected })
        #expect(removed.contains { $0.category == .preferences })

        let mystery = result.candidates.first {
            $0.url.lastPathComponent == "org.example.mystery"
        }
        #expect(mystery?.eligibility == .blocked)
        #expect(mystery?.confidence == .review)
    }

    @Test("Incomplete inventory blocks every leftover")
    func orphanScannerRequiresCompleteInventory() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        try write(
            300,
            to: home.appendingPathComponent("Library/Caches/org.example.removed/blob")
        )

        let result = await OrphanScanner(policy: makePolicy(home)).scan(
            installedBundleIDs: [],
            frozenBundleIDs: ["org.example.removed": "Removed App"],
            inventoryComplete: false
        )

        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.allSatisfy { $0.eligibility == .blocked })
        #expect(!result.notes.isEmpty)
    }

    @Test("Orphan scan handles bundle IDs without CaseInsensitive conflicts")
    func orphanScannerCaseConflicts() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        try write(
            300,
            to: home.appendingPathComponent("Library/Caches/Org.Example.Removed/blob")
        )

        let result = await OrphanScanner(policy: makePolicy(home)).scan(
            installedBundleIDs: ["org.example.removed"],
            frozenBundleIDs: ["org.example.removed": "Removed App"],
            inventoryComplete: true
        )

        #expect(result.candidates.isEmpty)
    }

    // MARK: - StorageScanner

    @Test("Storage listing sorts by size and marks only cleanup folders removable")
    func storageListingSortsAndGates() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let caches = home.appendingPathComponent("Library/Caches")

        try write(5_000, to: caches.appendingPathComponent("big/blob"))
        try write(10, to: caches.appendingPathComponent("small/blob"))
        try write(
            10,
            to: home.appendingPathComponent("Library/Preferences/org.example.editor.plist")
        )
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("Library/Preferences/nested"),
            withIntermediateDirectories: true
        )

        let scanner = StorageScanner(policy: makePolicy(home))

        let listing = try await scanner.list(caches)
        #expect(listing.entries.count == 2)
        #expect(listing.entries.first?.name == "big")
        #expect(listing.entries.allSatisfy { $0.candidate != nil })
        #expect(listing.entries.allSatisfy { $0.candidate?.eligibility == .manual })
        #expect(listing.entries.allSatisfy { $0.candidate?.source == .storage })

        let homeListing = try await scanner.list(home)
        let library = homeListing.entries.first { $0.name == "Library" }
        #expect(library != nil)
        #expect(library?.candidate == nil)
        #expect(library?.blockedReason != nil)

        let preferences = try await scanner.list(
            home.appendingPathComponent("Library/Preferences")
        )
        let plist = preferences.entries.first { $0.name == "org.example.editor.plist" }
        let nested = preferences.entries.first { $0.name == "nested" }
        #expect(plist?.candidate != nil)
        #expect(nested?.candidate == nil)
        #expect(nested?.blockedReason != nil)
    }

    @Test("Storage refuses Documents, Desktop, Downloads, Keychains and system roots")
    func storageRefusesProtectedFolders() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        for name in ["Documents", "Desktop", "Downloads", "Library/Keychains"] {
            let url = home.appendingPathComponent(name)
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: true
            )
        }

        let scanner = StorageScanner(policy: makePolicy(home))

        for name in ["Documents", "Desktop", "Downloads", "Library/Keychains"] {
            await #expect(throws: (any Error).self) {
                try await scanner.list(home.appendingPathComponent(name))
            }
        }

        await #expect(throws: (any Error).self) {
            try await scanner.list(URL(fileURLWithPath: "/System"))
        }

        #expect(
            StorageScanner.prohibitedReason(
                home.appendingPathComponent("Documents/notes.txt"),
                home: home
            ) != nil
        )
        #expect(
            StorageScanner.prohibitedReason(
                home.appendingPathComponent("Pictures"),
                home: home
            ) == nil
        )
    }

    // MARK: - OperationCoordinator cleanup

    @Test("Cleanup move records history and moves only the approved item")
    func cleanupMoveRecordsHistory() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let policy = makePolicy(home)
        let item = home.appendingPathComponent("Library/Caches/org.example.editor")
        try write(700, to: item.appendingPathComponent("blob"))

        let candidate = try makeCandidate(
            item,
            category: .cache,
            policy: policy,
            source: .junk
        )

        let coordinator = OperationCoordinator(
            policy: policy,
            trashService: FakeTrash(
                directory: home.appendingPathComponent("FakeTrash")
            ),
            historyURL: home.appendingPathComponent("history.json")
        )

        let entry = try await coordinator.executeCleanup(
            title: "Junk Cleanup",
            candidates: [candidate],
            selection: [candidate.id]
        )

        #expect(entry.items.count == 1)
        #expect(entry.items.first?.outcome == .moved)
        #expect(entry.items.first?.source == .junk)
        #expect(!FileManager.default.fileExists(atPath: item.path))

        let trashed = try #require(entry.items.first?.trashed)
        #expect(FileManager.default.fileExists(atPath: trashed.path))

        let history = try await coordinator.history()
        #expect(history.count == 1)
        #expect(history.first?.appName == "Junk Cleanup")
    }

    @Test("Cleanup refuses uninstaller-sourced and blocked candidates")
    func cleanupRefusesInvalidSelection() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let policy = makePolicy(home)
        let item = home.appendingPathComponent("Library/Caches/org.example.editor")
        try write(64, to: item.appendingPathComponent("blob"))

        let coordinator = OperationCoordinator(
            policy: policy,
            trashService: FakeTrash(
                directory: home.appendingPathComponent("FakeTrash")
            ),
            historyURL: home.appendingPathComponent("history.json")
        )

        let uninstaller = try makeCandidate(
            item,
            category: .cache,
            policy: policy,
            source: .uninstaller
        )

        await #expect(throws: (any Error).self) {
            _ = try await coordinator.executeCleanup(
                title: "Wrong source",
                candidates: [uninstaller],
                selection: [uninstaller.id]
            )
        }

        let blocked = try makeCandidate(
            item,
            category: .cache,
            policy: policy,
            eligibility: .blocked,
            source: .orphan
        )

        await #expect(throws: (any Error).self) {
            _ = try await coordinator.executeCleanup(
                title: "Blocked",
                candidates: [blocked],
                selection: [blocked.id]
            )
        }

        #expect(FileManager.default.fileExists(atPath: item.path))
    }

    @Test("Cleanup fails safely when the item changed after scanning")
    func cleanupFailsOnChangedItem() async throws {
        let home = try makeHome()
        defer { removeHome(home) }

        let policy = makePolicy(home)
        let item = home.appendingPathComponent("Library/Caches/org.example.editor")
        try write(64, to: item.appendingPathComponent("blob"))

        let candidate = try makeCandidate(
            item,
            category: .cache,
            policy: policy,
            source: .junk
        )

        // Replace the folder with a new object after the scan.
        try FileManager.default.removeItem(at: item)
        try write(64 + 17, to: item.appendingPathComponent("other"))

        let coordinator = OperationCoordinator(
            policy: policy,
            trashService: FakeTrash(
                directory: home.appendingPathComponent("FakeTrash")
            ),
            historyURL: home.appendingPathComponent("history.json")
        )

        let entry = try await coordinator.executeCleanup(
            title: "Junk Cleanup",
            candidates: [candidate],
            selection: [candidate.id]
        )

        #expect(entry.items.first?.outcome == .failed)
        #expect(FileManager.default.fileExists(atPath: item.path))
    }
}
