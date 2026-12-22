import Testing
import Foundation
@testable import BanishCore

private func realTemporaryDirectory() -> String {
    // realpath gives /private/var, which verifyAncestors requires (no symlinked ancestors).
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    realpath(FileManager.default.temporaryDirectory.path, &buffer)
    return String(cString: buffer)
}

private func makeFixtureHome() throws -> URL {
    let home = URL(fileURLWithPath: realTemporaryDirectory())
        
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
                category: .cache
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
                category: .cache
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
