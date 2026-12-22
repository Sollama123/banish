import Testing
import Foundation
@testable import BanishCore

/// A fake Mac inside a temp folder. Every path handed to the fake Trash or the
/// fake launchctl is checked to be inside it.
private struct Fixture {
    let home: URL
    let policy: PathPolicy
    var trash: FakeTrash { FakeTrash(root: home) }
    let launch: FakeLaunch

    init() throws {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        realpath(FileManager.default.temporaryDirectory.path, &buffer)
        home = URL(fileURLWithPath: String(cString: buffer))
            .appendingPathComponent("banish-test-" + UUID().uuidString)
        for folder in ["Applications", "Library/Application Support", "Library/Caches",
                       "Library/Preferences", "Library/LaunchAgents", "Library/Containers",
                       "Library/Group Containers", "Library/Logs", "Trash"] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        policy = PathPolicy(home: home, applicationRoots: [home.appendingPathComponent("Applications")])
        launch = FakeLaunch(root: home)
    }

    func url(_ path: String) -> URL { home.appendingPathComponent(path) }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url(path).path) }

    @discardableResult
    func write(_ path: String, _ text: String = "data") throws -> URL {
        let file = url(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }

    func plist(_ path: String, _ values: [String: Any]) throws {
        let file = try write(path)
        try PropertyListSerialization.data(fromPropertyList: values, format: .xml, options: 0).write(to: file)
    }

    func app(_ path: String, id: String, name: String) throws {
        try plist(path + "/Contents/Info.plist", ["CFBundleIdentifier": id, "CFBundleName": name])
    }

    func inventory() throws -> [InstalledApp] { try AppDiscovery(policy: policy).load().apps }

    func scan(_ id: String, at path: String? = nil,
              groups: [String: Set<String>] = [:]) async throws -> (InstalledApp, ScanResult) {
        let all = try inventory()
        let app = try #require(all.first {
            $0.bundleID == id && (path == nil || $0.url.path == url(path!).path)
        })
        let scanner = FootprintScanner(policy: policy) { CodeInfo(appGroups: groups[$0.lastPathComponent] ?? []) }
        return (app, try await scanner.scan(app, inventory: all))
    }

    func coordinator(_ trash: (any TrashOperating)? = nil) -> OperationCoordinator {
        OperationCoordinator(policy: policy, trashService: trash ?? self.trash, launchControl: launch)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }
}

private struct FakeTrash: TrashOperating {
    let root: URL
    var refuses: String? = nil

    func folder(for original: URL) throws -> URL { root.appendingPathComponent("Trash") }

    func trash(_ url: URL) throws -> URL {
        guard url.path.hasPrefix(root.path + "/") else {
            Issue.record("Tried to trash a path outside the fixture: \(url.path)")
            throw BanishError.unsafe("outside fixture")
        }
        if url.lastPathComponent == refuses { throw BanishError.unavailable("Not permitted.") }
        var destination = try folder(for: url).appendingPathComponent(url.lastPathComponent)
        // Same collision behaviour as macOS: never overwrite.
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = try folder(for: url).appendingPathComponent(UUID().uuidString + url.lastPathComponent)
        }
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }
}

private final class FakeLaunch: LaunchControlling, @unchecked Sendable {
    let root: URL
    var unloaded: [String] = []
    var loaded: [String] = []
    init(root: URL) { self.root = root }
    func unload(label: String) { unloaded.append(label) }
    func load(plist: URL) {
        #expect(plist.path.hasPrefix(root.path + "/"))
        loaded.append(plist.lastPathComponent)
    }
}

@Suite("Matching")
struct MatchingTests {
    private func names(_ result: ScanResult) -> Set<String> {
        Set(result.candidates.map { $0.url.lastPathComponent })
    }

    @Test("Prefix-colliding and sibling apps keep their own files")
    func prefixCollisions() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Foo.app", id: "com.foo.app", name: "Foo")
        try f.app("Applications/Foo Beta.app", id: "com.foo.app.beta", name: "Foo Beta")
        try f.app("Applications/Store.app", id: "com.foo.appstore", name: "Store")
        for name in ["com.foo.app.plist", "com.foo.app.beta.plist", "com.foo.appstore.plist",
                     "com.foo.app.beta.helper.plist", "com.foo.app.helper.plist"] {
            try f.write("Library/Preferences/" + name)
        }
        try f.write("Library/Caches/com.foo.appstore/x")

        let (_, result) = try await f.scan("com.foo.app")
        #expect(names(result) == ["Foo.app", "com.foo.app.plist", "com.foo.app.helper.plist"])
    }

    @Test("A shared vendor folder is never matched; an exact app-name folder is manual")
    func vendorFolder() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Editor.app", id: "org.acme.editor", name: "Acme Editor")
        try f.app("Applications/Paint.app", id: "org.acme.paint", name: "Acme Paint")
        try f.write("Library/Application Support/Acme/shared")
        try f.write("Library/Application Support/Acme Editor/mine")
        try f.write("Library/Application Support/Acme Editor Extras/not-mine")

        let (_, result) = try await f.scan("org.acme.editor")
        #expect(names(result) == ["Editor.app", "Acme Editor"])
        #expect(result.candidates.last?.preselected == false)
    }

    @Test("Only certain items are preselected; helpers, updaters and containers are found")
    func preselection() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/Ed.app", id: "org.acme.editor", name: "Editor")
        try f.app("Applications/Ed.app/Contents/XPCServices/H.xpc", id: "org.acme.editor.helper", name: "H")
        try f.write("Library/Caches/org.acme.editor/x")
        try f.write("Library/Caches/org.acme.editor.helper/x")
        try f.write("Library/Caches/org.acme.editor.ShipIt/x")
        try f.write("Library/Containers/org.acme.editor/x")
        try f.write("Library/Preferences/org.acme.editor.plist")

        let (_, result) = try await f.scan("org.acme.editor")
        let ticked = Set(result.candidates.filter(\.preselected).map { $0.url.lastPathComponent })
        #expect(ticked == ["Ed.app", "org.acme.editor", "org.acme.editor.helper", "org.acme.editor.ShipIt"])
        let container = result.candidates.first { $0.category == .containers }
        #expect(container?.eligibility == .manual)
    }

    @Test("Group containers come from the signature and shared ones are blocked")
    func groups() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/B.app", id: "org.acme.b", name: "Bravo")
        try f.write("Library/Group Containers/TEAM.mine/x")
        try f.write("Library/Group Containers/TEAM.shared/x")
        try f.write("Library/Group Containers/TEAM.unrelated/x")

        let (_, result) = try await f.scan("org.acme.a", groups: [
            "A.app": ["TEAM.mine", "TEAM.shared"], "B.app": ["TEAM.shared"]
        ])
        let found = Dictionary(uniqueKeysWithValues: result.candidates.map { ($0.url.lastPathComponent, $0.eligibility) })
        #expect(found["TEAM.mine"] == .manual)
        #expect(found["TEAM.shared"] == .blocked)
        #expect(found["TEAM.unrelated"] == nil)
    }

    @Test("A second copy of an app keeps the shared data; vendor subfolders are scanned")
    func duplicates() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/Old/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x")

        let (_, result) = try await f.scan("org.acme.a", at: "Applications/Old/A.app")
        #expect(result.candidates.first?.eligibility == .standard)
        #expect(result.candidates.dropFirst().allSatisfy { $0.eligibility == .blocked })
        #expect(result.candidates.count == 2)
    }

    @Test("Symlinks are skipped, Apple apps are protected, system items are only noted")
    func linksAndProtection() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.app("Applications/Pages.app", id: "com.apple.Pages", name: "Pages")
        try f.write("Applications/A.app/Contents/Library/SystemExtensions/n.systemextension/x")
        try f.write("Documents/keep")
        try FileManager.default.createSymbolicLink(
            at: f.url("Library/Caches/org.acme.a"), withDestinationURL: f.url("Documents"))

        let (_, result) = try await f.scan("org.acme.a")
        #expect(result.candidates.count == 1)
        #expect(!result.warnings.isEmpty)
        #expect(result.notes.contains { $0.contains("system extension") })
        #expect(try f.inventory().first { $0.bundleID == "com.apple.Pages" }?.protected == true)
    }

    @Test("Leftovers: nothing preselected, installed and same-developer items stay")
    func leftovers() async throws {
        let f = try Fixture(); defer { f.remove() }
        for name in ["org.acme.installed", "org.acme.installed.helper", "org.acme.gone",
                     "net.other.tool", "io.known.elsewhere", "com.apple.thing", "PlainName"] {
            try f.write("Library/Caches/\(name)/x")
        }
        try f.write("Library/Containers/net.other.tool/x")

        let scanner = OrphanScanner(policy: f.policy) { $0 == "io.known.elsewhere" }
        let result = await scanner.scan(
            installedBundleIDs: ["org.acme.installed"], frozenBundleIDs: [:], inventoryComplete: true)
        let found = Dictionary(uniqueKeysWithValues: result.candidates.map { ($0.bundleID, $0.eligibility) })
        #expect(found == ["org.acme.gone": .blocked, "net.other.tool": .manual])
        #expect(result.candidates.allSatisfy { !$0.preselected })

        let partial = await scanner.scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: false)
        #expect(partial.candidates.allSatisfy { $0.eligibility == .blocked })
    }
}

@Suite("Remove and put back")
struct RemovalTests {
    private func setUp() async throws -> (Fixture, InstalledApp, ScanResult) {
        let f = try Fixture()
        try f.app("Applications/A.app", id: "org.acme.a", name: "Alpha")
        try f.write("Library/Caches/org.acme.a/x", "cache")
        try f.write("Library/Preferences/org.acme.a.plist", "prefs")
        try f.plist("Library/LaunchAgents/whatever.plist", [
            "Label": "whatever",
            "ProgramArguments": [f.url("Applications/A.app/Contents/MacOS/a").path]
        ])
        let (app, result) = try await f.scan("org.acme.a")
        return (f, app, result)
    }

    @Test("Everything goes and comes back after a relaunch, permissions intact")
    func roundTrip() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        try FileManager.default.setAttributes([.posixPermissions: 0o640],
            ofItemAtPath: f.url("Library/Preferences/org.acme.a.plist").path)
        let (_, rescanned) = try await f.scan("org.acme.a")
        #expect(rescanned.candidates.count == scan.candidates.count)
        // Something with the same name is already in the Trash.
        try f.write("Trash/org.acme.a/older")

        let entry = try await f.coordinator().execute(
            app: app, candidates: rescanned.candidates,
            selection: Set(rescanned.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.allSatisfy { $0.outcome == .moved })
        #expect(entry.items.first?.category == .application)
        #expect(!f.exists("Applications/A.app"))
        #expect(f.launch.unloaded == ["whatever"])

        // A new coordinator reads the record from disk, like a relaunched app.
        let failures = try await f.coordinator().putBackAll(entryID: entry.id)

        #expect(failures.isEmpty)
        #expect(f.exists("Applications/A.app/Contents/Info.plist"))
        #expect(try String(contentsOf: f.url("Library/Caches/org.acme.a/x"), encoding: .utf8) == "cache")
        let mode = try FileManager.default.attributesOfItem(
            atPath: f.url("Library/Preferences/org.acme.a.plist").path)[.posixPermissions] as? Int
        #expect(mode == 0o640)
        #expect(f.launch.loaded == ["whatever.plist"])
        #expect(f.exists("Trash/org.acme.a/older"))
    }

    @Test("If the app cannot be moved, its data stays")
    func appFailureLeavesData() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        var trash = f.trash
        trash.refuses = "A.app"

        let entry = try await f.coordinator(trash).execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.first?.outcome == .failed)
        #expect(entry.items.dropFirst().allSatisfy { $0.outcome == .deferred })
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
    }

    @Test("A running app moves nothing")
    func running() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        await #expect(throws: (any Error).self) {
            _ = try await f.coordinator().execute(
                app: app, candidates: scan.candidates,
                selection: Set(scan.candidates.map(\.id)), isRunning: { true })
        }
        #expect(f.exists("Applications/A.app"))
    }

    @Test("Emptied Trash and occupied destinations are reported, nothing overwritten")
    func putBackProblems() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        let coordinator = f.coordinator()
        let entry = try await coordinator.execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })
        try f.write("Library/Preferences/org.acme.a.plist", "newer")
        try FileManager.default.removeItem(at: f.url("Trash/org.acme.a"))

        let failures = try await coordinator.putBackAll(entryID: entry.id)

        #expect(failures.count == 2)
        #expect(failures.contains { $0.contains("no longer in the Trash") })
        #expect(failures.contains { $0.contains("already at the original location") })
        #expect(try String(contentsOf: f.url("Library/Preferences/org.acme.a.plist"), encoding: .utf8) == "newer")
        #expect(f.exists("Applications/A.app"))
    }

    @Test("A crash between move and record is repaired from the disk")
    func recovery() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        _ = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        // Rewind the manifest to what was on disk before the first move.
        let file = f.url("Library/Application Support/Banish/history.json")
        var entries = try JSONDecoder().decode([HistoryEntry].self, from: Data(contentsOf: file))
        for index in entries[0].items.indices {
            entries[0].items[index].outcome = .pending
            entries[0].items[index].trashed = nil
        }
        try JSONEncoder().encode(entries).write(to: file)

        let repaired = try await f.coordinator().history()
        #expect(repaired[0].items.allSatisfy { $0.outcome == .moved && $0.trashed != nil })
    }

    @Test("History written by 0.1 is still read and can be put back")
    func oldHistory() async throws {
        let f = try Fixture(); defer { f.remove() }
        let item = try f.write("Trash/blob", "old")
        let root = try FileSafety.identity(f.url("Library/Caches"))
        let identity = try FileSafety.identity(item)
        func json(_ value: FileIdentity) throws -> String {
            String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        }
        let history = """
        [{"appName":"Junk Cleanup","date":700000000,"id":"\(UUID())","items":[{"bytes":3,
        "bundleID":"blob","category":"Caches","id":"\(UUID())","identity":\(try json(identity)),
        "message":"Moved to Trash.","original":"\(f.url("Library/Caches/blob").absoluteString)",
        "outcome":"moved","rootIdentity":\(try json(root)),"source":"junk","trashed":"\(item.absoluteString)"}]}]
        """
        try f.write("Library/Application Support/Banish/history.json", history)

        let coordinator = f.coordinator()
        let entry = try #require(try await coordinator.history().first)
        try await coordinator.putBack(entryID: entry.id, itemID: entry.items[0].id)
        #expect(f.exists("Library/Caches/blob"))
    }

    @Test("Removing leftovers records them and can be undone")
    func leftoversRoundTrip() async throws {
        let f = try Fixture(); defer { f.remove() }
        try f.write("Library/Caches/net.other.tool/x")
        let scan = await OrphanScanner(policy: f.policy)
            .scan(installedBundleIDs: [], frozenBundleIDs: [:], inventoryComplete: true)
        let coordinator = f.coordinator()

        let entry = try await coordinator.executeCleanup(
            title: "Leftovers", candidates: scan.candidates, selection: Set(scan.candidates.map(\.id)))
        #expect(!f.exists("Library/Caches/net.other.tool"))
        #expect(try await coordinator.putBackAll(entryID: entry.id).isEmpty)
        #expect(f.exists("Library/Caches/net.other.tool/x"))
    }

    @Test("Items changed since the scan are left alone")
    func changed() async throws {
        let (f, app, scan) = try await setUp(); defer { f.remove() }
        try FileManager.default.removeItem(at: f.url("Library/Preferences/org.acme.a.plist"))
        try f.write("Library/Preferences/org.acme.a.plist", "replaced")

        let entry = try await f.coordinator().execute(
            app: app, candidates: scan.candidates,
            selection: Set(scan.candidates.map(\.id)), isRunning: { false })

        #expect(entry.items.first { $0.category == .preferences }?.outcome == .failed)
        #expect(f.exists("Library/Preferences/org.acme.a.plist"))
    }
}
