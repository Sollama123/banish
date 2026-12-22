import Foundation
import Darwin

public protocol TrashOperating: Sendable {
    func trash(_ url: URL) throws -> URL
    /// The Trash that items from `original` go to.
    func folder(for original: URL) throws -> URL
}

public struct SystemTrash: TrashOperating {
    public init() {}

    public func trash(_ url: URL) throws -> URL {
        var result: NSURL?

        try FileManager.default.trashItem(at: url, resultingItemURL: &result)

        guard let result else {
            throw BanishError.unavailable("macOS did not return a Trash location.")
        }

        return result as URL
    }

    public func folder(for original: URL) throws -> URL {
        try FileManager.default.url(
            for: .trashDirectory,
            in: .userDomainMask,
            appropriateFor: original.deletingLastPathComponent(),
            create: false
        )
    }
}

public protocol LaunchControlling: Sendable {
    func unload(label: String)
    func load(plist: URL)
}

/// `launchctl` in the user's own session. Best effort; never `disable`.
public struct SystemLaunchControl: LaunchControlling {
    public init() {}

    public func unload(label: String) {
        run(["bootout", "gui/\(getuid())/\(label)"])
    }

    public func load(plist: URL) {
        run(["bootstrap", "gui/\(getuid())", plist.path])
    }

    private func run(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        if (try? process.run()) != nil { process.waitUntilExit() }
    }
}

public actor OperationCoordinator {
    private let policy: PathPolicy
    private let trashService: any TrashOperating
    private let launchControl: any LaunchControlling
    private let historyURL: URL

    private var entries: [HistoryEntry] = []
    private var loaded = false
    private var busy = false

    public init(
        policy: PathPolicy = PathPolicy(),
        trashService: any TrashOperating = SystemTrash(),
        launchControl: any LaunchControlling = SystemLaunchControl(),
        historyURL: URL? = nil
    ) {
        self.policy = policy
        self.trashService = trashService
        self.launchControl = launchControl
        self.historyURL = historyURL ??
            policy.library.appendingPathComponent("Application Support/Banish/history.json")
    }

    private func loadIfNeeded() throws {
        guard !loaded else { return }

        do {
            try FileSafety.verifyAncestors(of: historyURL)
            _ = try FileSafety.identity(historyURL)
            entries = try JSONDecoder().decode(
                [HistoryEntry].self, from: Data(contentsOf: historyURL)
            )
        } catch let error as POSIXError where error.code == .ENOENT {
            entries = []
        }

        var changed = false

        for entry in entries.indices {
            for index in entries[entry].items.indices {
                let item = entries[entry].items[index]
                guard item.outcome == .pending || item.outcome == .restoring else { continue }
                recover(&entries[entry].items[index])
                changed = true
            }
        }

        if changed { try save() }

        loaded = true
    }

    /// Banish quit in the middle of a move: look at the disk to see where the item is.
    private func recover(_ item: inout HistoryItem) {
        func matches(_ url: URL) -> Bool {
            (try? FileSafety.identity(url))?.samePersisted(as: item.identity) == true
        }

        if matches(item.original) {
            item.outcome = item.outcome == .restoring ? .restored : .failed
            item.message = item.outcome == .restored
                ? "Restored to the original location."
                : "Banish quit before moving this. It is where it was."
            return
        }

        let guess = item.trashed ?? (try? trashService.folder(for: item.original))?
            .appendingPathComponent(item.original.lastPathComponent)

        if let guess, matches(guess) {
            item.trashed = guess
            item.outcome = .moved
            item.message = "Moved to Trash."
        } else {
            item.outcome = .unresolved
            item.message = "Banish quit during this move and cannot find the item. Look in the Trash."
        }
    }

    private func save() throws {
        let fm = FileManager.default
        let folder = historyURL.deletingLastPathComponent()

        try FileSafety.verifyAncestors(of: folder)

        do {
            let info = try FileSafety.identity(folder)

            guard info.directory else {
                throw BanishError.unsafe(
                    "History storage is not a directory."
                )
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            try fm.createDirectory(
                at: folder,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
        }

        try FileSafety.verifyAncestors(of: historyURL)

        do {
            let info = try FileSafety.identity(historyURL)

            guard !info.directory else {
                throw BanishError.unsafe(
                    "History storage is not a regular file."
                )
            }
        } catch let error as POSIXError where error.code == .ENOENT {
            // New history file.
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        let data = try encoder.encode(entries)

        try data.write(to: historyURL, options: .atomic)

        try fm.setAttributes(
            [.posixPermissions: 0o600],
            ofItemAtPath: historyURL.path
        )
    }

    public func history() throws -> [HistoryEntry] {
        try loadIfNeeded()
        return entries
    }

    private func begin() throws {
        guard !busy else {
            throw BanishError.unavailable("Another operation is in progress.")
        }
        try loadIfNeeded()
        busy = true
    }

    /// The manifest is on disk before anything moves.
    private func record(_ title: String, _ plan: [Candidate]) throws {
        entries.insert(
            HistoryEntry(id: UUID(), appName: title, date: Date(), items: plan.map { HistoryItem(candidate: $0) }),
            at: 0
        )

        do {
            try save()
        } catch {
            entries.removeFirst()
            throw error
        }
    }

    public func execute(
        app: InstalledApp,
        candidates: [Candidate],
        selection: Set<String>,
        isRunning: @Sendable () async -> Bool
    ) async throws -> HistoryEntry {
        try begin()
        defer { busy = false }

        guard !app.protected else {
            throw BanishError.unsafe("Protected application.")
        }

        let plan = RemovalPlanner.make(candidates: candidates, selection: selection)

        guard !plan.isEmpty,
              plan.allSatisfy({ $0.bundleID == app.bundleID && $0.appURL.path == app.url.path }) else {
            throw BanishError.unsafe("The removal selection is invalid.")
        }

        try FileSafety.verifyAncestors(of: app.url)

        guard try FileSafety.identity(app.url) == app.identity,
              try AppDiscovery.metadata(at: app.url).id == app.bundleID else {
            throw BanishError.changed
        }

        guard await !isRunning() else {
            throw BanishError.unavailable("\(app.name) is running. Quit it first. Nothing was moved.")
        }

        try record(app.name, plan)

        var appStayed = false

        for index in plan.indices {
            let candidate = plan[index]

            if appStayed {
                entries[0].items[index].outcome = .deferred
                entries[0].items[index].message = "Left in place because the app was not moved."
            } else if await isRunning() {
                entries[0].items[index].outcome = .deferred
                entries[0].items[index].message = "Left in place: the app or a helper is running."
            } else {
                move(candidate, index: index)
            }

            if candidate.category == .application, entries[0].items[index].outcome != .moved {
                appStayed = true
            }

            // Do not begin another move if history cannot be saved.
            try save()
        }

        return entries[0]
    }

    /// Removes leftovers of apps that are already gone.
    public func executeCleanup(
        title: String,
        candidates: [Candidate],
        selection: Set<String>
    ) throws -> HistoryEntry {
        try begin()
        defer { busy = false }

        let plan = RemovalPlanner.make(candidates: candidates, selection: selection)

        guard !plan.isEmpty,
              plan.count == selection.count,
              plan.allSatisfy({ $0.source == .orphan && $0.eligibility == .manual }) else {
            throw BanishError.unsafe("The removal selection is invalid.")
        }

        try record(title, plan)

        for index in plan.indices {
            move(plan[index], index: index)
            try save()
        }

        return entries[0]
    }

    private func move(_ candidate: Candidate, index: Int) {
        func finish(_ outcome: ItemOutcome, _ message: String) {
            entries[0].items[index].outcome = outcome
            entries[0].items[index].message = message
        }

        do {
            try policy.validate(candidate)
        } catch {
            return finish(.failed, error.localizedDescription)
        }

        let label = candidate.category == .launchAgents ? agentLabel(candidate.url) : nil
        if let label { launchControl.unload(label: label) }

        let destination: URL
        do {
            destination = try trashService.trash(candidate.url)
        } catch {
            if label != nil { launchControl.load(plist: candidate.url) }
            return finish(
                (try? FileSafety.identity(candidate.url)) == candidate.identity ? .failed : .unresolved,
                "macOS refused to move this (\(error.localizedDescription)) If it needs an administrator or Full Disk Access, drag it to the Trash in Finder."
            )
        }

        entries[0].items[index].trashed = destination

        // Without Full Disk Access the Trash may be unreadable; macOS already confirmed the move.
        if let moved = try? FileSafety.identity(destination), !moved.sameObject(as: candidate.identity) {
            return finish(.unresolved, "The move could not be verified. Look in the Trash.")
        }

        finish(.moved, "Moved to Trash.")
    }

    private func agentLabel(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let label = plist["Label"] as? String,
              !label.isEmpty, label.count <= 200,
              !label.lowercased().hasPrefix("com.apple."),
              label.allSatisfy({ $0.isLetter || $0.isNumber || "._-".contains($0) }) else {
            return nil
        }
        return label
    }

    public func putBack(entryID: UUID, itemID: UUID) throws {
        try begin()
        defer { busy = false }

        guard let entry = entries.firstIndex(where: { $0.id == entryID }),
              let item = entries[entry].items.firstIndex(where: { $0.id == itemID }) else {
            throw BanishError.missing
        }

        try restore(entry, item)
    }

    /// Puts back everything from one removal that still can be. Returns what could not.
    public func putBackAll(entryID: UUID) throws -> [String] {
        try begin()
        defer { busy = false }

        guard let entry = entries.firstIndex(where: { $0.id == entryID }) else {
            throw BanishError.missing
        }

        var failures: [String] = []

        // The app comes first in the record, so its agents load after it is back.
        for item in entries[entry].items.indices where entries[entry].items[item].outcome == .moved {
            do {
                try restore(entry, item)
            } catch {
                failures.append("\(entries[entry].items[item].original.lastPathComponent): \(error.localizedDescription)")
            }
        }

        return failures
    }

    private func restore(_ entry: Int, _ item: Int) throws {
        let record = entries[entry].items[item]

        guard record.outcome == .moved, let trashed = record.trashed else {
            throw BanishError.missing
        }

        do {
            let root = try policy.authorizedRoot(for: record.original, category: record.category)

            try FileSafety.verifyAncestors(of: record.original)

            let currentRoot = try FileSafety.identity(root)

            // A vendor folder under Applications is re-checked by path only.
            guard record.category == .application || currentRoot.samePersisted(as: record.rootIdentity) else {
                throw BanishError.unsafe("The original parent folder has changed.")
            }

            guard trashed.deletingLastPathComponent().path ==
                    (try trashService.folder(for: record.original)).path else {
                throw BanishError.unsafe("The recorded item is not in the expected Trash.")
            }

            let current: FileIdentity
            do {
                try FileSafety.verifyAncestors(of: trashed)
                current = try FileSafety.identity(trashed)
            } catch let error as POSIXError where error.code == .ENOENT {
                throw BanishError.emptied
            } catch let error as POSIXError where error.code == .EPERM || error.code == .EACCES {
                throw BanishError.unavailable(
                    "macOS will not let Banish read the Trash. Grant Full Disk Access, or use Put Back in Finder."
                )
            }

            guard current.samePersisted(as: record.identity),
                  current.device == currentRoot.device else {
                throw BanishError.missing
            }

            try FileSafety.verifyVacant(record.original)

            entries[entry].items[item].outcome = .restoring
            try save()

            // Atomic, never overwrites; permissions and ownership travel with the item.
            let result = trashed.withUnsafeFileSystemRepresentation { source in
                record.original.withUnsafeFileSystemRepresentation { target in
                    guard let source, let target else { return Int32(-1) }
                    return renamex_np(source, target, UInt32(RENAME_EXCL))
                }
            }

            guard result == 0 else {
                if errno == EEXIST { throw BanishError.occupied }
                throw BanishError.unavailable("macOS could not restore this item: \(String(cString: strerror(errno))).")
            }

            entries[entry].items[item].outcome = .restored
            entries[entry].items[item].message = "Restored to the original location."
            try save()

            if record.category == .launchAgents { launchControl.load(plist: record.original) }
        } catch {
            if entries[entry].items[item].outcome != .restored {
                // Still restorable later: the item has not left the Trash.
                if case BanishError.emptied = error {
                    entries[entry].items[item].outcome = .unresolved
                } else {
                    entries[entry].items[item].outcome = .moved
                }
                entries[entry].items[item].message = error.localizedDescription
                try save()
            }
            throw error
        }
    }
}
