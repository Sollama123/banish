import Foundation
import Darwin

public protocol TrashOperating: Sendable {
    func trash(_ url: URL) throws -> URL
}

public struct SystemTrash: TrashOperating {
    public init() {}

    public func trash(_ url: URL) throws -> URL {
        var result: NSURL?

        try FileManager.default.trashItem(
            at: url,
            resultingItemURL: &result
        )

        guard let result else {
            throw BanishError.unavailable(
                "macOS did not return a Trash location."
            )
        }

        return result as URL
    }
}

public actor OperationCoordinator {
    private let policy: PathPolicy
    private let trashService: any TrashOperating
    private let historyURL: URL

    private var entries: [HistoryEntry] = []
    private var loaded = false
    private var busy = false

    public init(
        policy: PathPolicy = PathPolicy(),
        trashService: any TrashOperating = SystemTrash(),
        historyURL: URL? = nil
    ) {
        self.policy = policy
        self.trashService = trashService
        self.historyURL = historyURL ??
            policy.library
                .appendingPathComponent("Application Support")
                .appendingPathComponent("Banish")
                .appendingPathComponent("history.json")
    }

    private func loadIfNeeded() throws {
        guard !loaded else { return }

        let folder = historyURL.deletingLastPathComponent()

        do {
            try FileSafety.verifyAncestors(of: folder)
            _ = try FileSafety.identity(folder)

            do {
                _ = try FileSafety.identity(historyURL)
                let data = try Data(contentsOf: historyURL)

                entries = try JSONDecoder().decode(
                    [HistoryEntry].self,
                    from: data
                )
            } catch let error as POSIXError
                        where error.code == .ENOENT {
                entries = []
            }
        } catch let error as POSIXError
                    where error.code == .ENOENT {
            entries = []
        }

        var changed = false

        for entryIndex in entries.indices {
            for itemIndex in entries[entryIndex].items.indices {
                let state = entries[entryIndex].items[itemIndex].outcome

                if state == .pending || state == .restoring {
                    entries[entryIndex].items[itemIndex].outcome =
                        .unresolved

                    entries[entryIndex].items[itemIndex].message =
                        "The previous operation was interrupted. Check Finder before taking further action."

                    changed = true
                }
            }
        }

        if changed {
            try save()
        }

        loaded = true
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
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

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

    public func execute(
        app: InstalledApp,
        candidates: [Candidate],
        selection: Set<String>,
        isRunning: @Sendable () async -> Bool
    ) async throws -> HistoryEntry {
        guard !busy else {
            throw BanishError.unavailable(
                "Another operation is in progress."
            )
        }

        busy = true
        defer { busy = false }

        try loadIfNeeded()

        guard !app.protected else {
            throw BanishError.unsafe("Protected application.")
        }

        let plan = RemovalPlanner.make(
            candidates: candidates,
            selection: selection
        )

        guard !plan.isEmpty,
              plan.allSatisfy({
                  $0.bundleID == app.bundleID &&
                  $0.appURL.path == app.url.path
              }) else {
            throw BanishError.unsafe(
                "The removal selection is invalid."
            )
        }

        try FileSafety.verifyAncestors(of: app.url)

        guard try FileSafety.identity(app.url) == app.identity,
              try AppDiscovery.metadata(at: app.url).id ==
                app.bundleID else {
            throw BanishError.changed
        }

        let entry = HistoryEntry(
            id: UUID(),
            appName: app.name,
            date: Date(),
            items: plan.map { HistoryItem(candidate: $0) }
        )

        entries.insert(entry, at: 0)

        do {
            try save()
        } catch {
            entries.removeFirst()
            throw error
        }

        for index in plan.indices {
            let candidate = plan[index]

            if await isRunning() {
                entries[0].items[index].outcome = .deferred
                entries[0].items[index].message =
                    "The application or a known helper is running."

                try save()
                continue
            }

            do {
                try policy.validate(candidate)

                if candidate.category != .application {
                    try FileSafety.verifyAncestors(of: app.url)

                    guard try FileSafety.identity(app.url) ==
                            app.identity else {
                        throw BanishError.changed
                    }
                }
            } catch {
                entries[0].items[index].outcome = .failed
                entries[0].items[index].message =
                    error.localizedDescription

                try save()
                continue
            }

            do {
                if candidate.category == .launchAgents {
                    bootOutLaunchAgent(
                        at: candidate.url,
                        bundleID: candidate.bundleID
                    )
                }

                let destination = try trashService.trash(candidate.url)

                entries[0].items[index].trashed = destination

                let resultingIdentity =
                    try FileSafety.identity(destination)

                guard resultingIdentity.sameObject(
                    as: candidate.identity
                ) else {
                    throw BanishError.changed
                }

                entries[0].items[index].outcome = .moved
                entries[0].items[index].message =
                    "Moved to Trash."
            } catch {
                let original = try? FileSafety.identity(candidate.url)

                if original == candidate.identity {
                    entries[0].items[index].outcome = .failed
                    entries[0].items[index].message =
                        "macOS could not move this item to Trash."
                } else {
                    entries[0].items[index].outcome = .unresolved
                    entries[0].items[index].message =
                        "The move could not be verified. Inspect Trash manually."
                }
            }

            // Do not begin another move if history persistence fails.
            try save()
        }

        return entries[0]
    }

    /// Stops a launch agent loaded in the user's GUI session. Never uses `disable`, never
    /// touches Apple labels, and ignores failure: the plist still moves to Trash.
    private func bootOutLaunchAgent(at url: URL, bundleID: String) {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data,
                  options: [],
                  format: nil
              ) as? [String: Any],
              let label = plist["Label"] as? String,
              !label.isEmpty,
              label.count <= 200,
              !label.lowercased().hasPrefix("com.apple."),
              label == bundleID || label.hasPrefix(bundleID + "."),
              label.allSatisfy({
                  $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_"
              }) else {
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())/\(label)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            // Best effort only.
        }
    }

    public func executeCleanup(
        title: String,
        candidates: [Candidate],
        selection: Set<String>
    ) async throws -> HistoryEntry {
        guard !busy else {
            throw BanishError.unavailable(
                "Another operation is in progress."
            )
        }

        busy = true
        defer { busy = false }

        try loadIfNeeded()

        let cleanup = CleanupPolicy(policy: policy)
        let plan = RemovalPlanner.make(
            candidates: candidates,
            selection: selection
        )
        let reviewed = Dictionary(
            candidates.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        guard !plan.isEmpty,
              plan.count == selection.count,
              plan.allSatisfy({
                  let original = reviewed[$0.id]
                  return original?.source != .uninstaller &&
                      original?.source != nil &&
                      $0.eligibility == .manual
              }) else {
            throw BanishError.unsafe(
                "The removal selection is invalid."
            )
        }

        let entry = HistoryEntry(
            id: UUID(),
            appName: title,
            date: Date(),
            items: plan.map { HistoryItem(candidate: $0) }
        )

        entries.insert(entry, at: 0)

        do {
            try save()
        } catch {
            entries.removeFirst()
            throw error
        }

        for index in plan.indices {
            let candidate = plan[index]

            do {
                try cleanup.validate(candidate)
            } catch {
                entries[0].items[index].outcome = .failed
                entries[0].items[index].message =
                    error.localizedDescription

                try save()
                continue
            }

            do {
                let destination = try trashService.trash(candidate.url)

                entries[0].items[index].trashed = destination

                let resultingIdentity =
                    try FileSafety.identity(destination)

                guard resultingIdentity.sameObject(
                    as: candidate.identity
                ) else {
                    throw BanishError.changed
                }

                entries[0].items[index].outcome = .moved
                entries[0].items[index].message =
                    "Moved to Trash."
            } catch {
                let original = try? FileSafety.identity(candidate.url)

                if original == candidate.identity {
                    entries[0].items[index].outcome = .failed
                    entries[0].items[index].message =
                        "macOS could not move this item to Trash."
                } else {
                    entries[0].items[index].outcome = .unresolved
                    entries[0].items[index].message =
                        "The move could not be verified. Inspect Trash manually."
                }
            }

            // Do not begin another move if history persistence fails.
            try save()
        }

        return entries[0]
    }

    public func putBack(
        entryID: UUID,
        itemID: UUID
    ) throws {
        guard !busy else {
            throw BanishError.unavailable(
                "Another operation is in progress."
            )
        }

        busy = true
        defer { busy = false }

        try loadIfNeeded()

        guard let entry = entries.firstIndex(where: {
            $0.id == entryID
        }),
        let item = entries[entry].items.firstIndex(where: {
            $0.id == itemID
        }) else {
            throw BanishError.missing
        }

        let record = entries[entry].items[item]

        guard record.outcome == .moved,
              let trashed = record.trashed else {
            throw BanishError.missing
        }

        do {
            let root: URL

            if (record.source ?? .uninstaller) == .uninstaller {
                root = try policy.authorizedRoot(
                    for: record.original,
                    category: record.category,
                    bundleID: record.bundleID
                )
            } else {
                root = try CleanupPolicy(policy: policy).authorizedRoot(
                    for: record.original,
                    category: record.category
                )
            }

            try FileSafety.verifyAncestors(of: record.original)
            try FileSafety.verifyAncestors(of: trashed)

            let currentRoot = try FileSafety.identity(root)

            guard currentRoot.sameObject(as: record.rootIdentity) else {
                throw BanishError.unsafe(
                    "The original parent folder has changed."
                )
            }

            let trashRoot = try FileManager.default.url(
                for: .trashDirectory,
                in: .userDomainMask,
                appropriateFor: record.original
                    .deletingLastPathComponent(),
                create: false
            )

            guard trashed.deletingLastPathComponent().path ==
                    trashRoot.path else {
                throw BanishError.unsafe(
                    "The recorded item is not in the expected Trash."
                )
            }

            let current = try FileSafety.identity(trashed)

            guard current.sameObject(as: record.identity),
                  current.device == currentRoot.device else {
                throw BanishError.missing
            }

            try FileSafety.verifyVacant(record.original)

            entries[entry].items[item].outcome = .restoring
            entries[entry].items[item].message =
                "Restoration in progress."

            try save()

            // Atomic no-overwrite rename on macOS.
            let result = trashed.withUnsafeFileSystemRepresentation {
                source in
                record.original.withUnsafeFileSystemRepresentation {
                    target in
                    guard let source, let target else {
                        return Int32(-1)
                    }

                    return renamex_np(
                        source,
                        target,
                        UInt32(RENAME_EXCL)
                    )
                }
            }

            guard result == 0 else {
                if errno == EEXIST {
                    throw BanishError.occupied
                }

                throw BanishError.unavailable(
                    "macOS could not restore this item."
                )
            }

            entries[entry].items[item].outcome = .restored
            entries[entry].items[item].message =
                "Restored to the original location."

            try save()
        } catch {
            if entries[entry].items[item].outcome == .restoring {
                let source = try? FileSafety.identity(trashed)

                if source?.sameObject(as: record.identity) == true {
                    entries[entry].items[item].outcome = .moved
                } else {
                    entries[entry].items[item].outcome = .unresolved
                }
            }

            if entries[entry].items[item].outcome != .restored {
                entries[entry].items[item].message =
                    error.localizedDescription

                try save()
            }

            throw error
        }
    }
}
