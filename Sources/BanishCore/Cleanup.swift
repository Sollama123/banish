import Foundation
import Darwin

/// Central authorization for the cleanup tabs (Storage, Junk Cleanup, Possible Leftovers).
///
/// Read authorization and Trash authorization are separate: Storage can look at a lot of the
/// home folder, but only items inside the approved cleanup roots can ever be moved. Every
/// cleanup move goes through `CleanupPolicy.validate` right before touching the Trash.
public struct CleanupPolicy: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    /// Names that are never cleanup candidates, whatever folder they appear in.
    public static func protectedReason(_ name: String) -> String? {
        let lower = name.lowercased()

        if name.hasPrefix(".") { return "Hidden item" }
        if lower.hasPrefix("com.apple.") || lower == "com.apple" ||
            lower.hasPrefix("group.com.apple.") {
            return "Apple-managed data"
        }
        if lower == "banish" || lower == "banish.app" ||
            lower == "com.sollama123.banish" ||
            lower.hasPrefix("com.sollama123.banish.") {
            return "Banish's own data"
        }
        if lower == "mobilesync" || lower == "crashreporter" ||
            lower == "diagnosticreports" || lower == "byhost" {
            return "Protected system data"
        }
        return nil
    }

    public static func isIdentifierShaped(_ name: String) -> Bool {
        name.count <= 200 &&
        name.range(
            of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#,
            options: .regularExpression
        ) != nil
    }

    public static func looksLikeHostID(_ value: String) -> Bool {
        let uuid = #"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"#
        if value.range(of: uuid, options: .regularExpression) != nil {
            return true
        }
        return value.count >= 8 && value.allSatisfy(\.isHexDigit)
    }

    /// Returns the approved root for a cleanup item, or throws when the item is outside the
    /// cleanup allowlist. Never authorizes Containers or Group Containers.
    public func authorizedRoot(
        for url: URL,
        category: Category
    ) throws -> URL {
        guard FileSafety.isCanonicalPath(url) else {
            throw BanishError.unsafe("Invalid filesystem path.")
        }

        let name = url.lastPathComponent

        if let reason = Self.protectedReason(name) {
            throw BanishError.unsafe("This item is protected (\(reason)).")
        }

        let library = policy.library
        let parent = url.deletingLastPathComponent()

        switch category {
        case .cache:
            let root = library.appendingPathComponent("Caches")
            guard parent.path == root.path else {
                throw BanishError.unsafe("Outside the approved cleanup folders.")
            }
            return root

        case .logs:
            let root = library.appendingPathComponent("Logs")
            let grandParent = parent.deletingLastPathComponent()
            guard parent.path == root.path ||
                  grandParent.path == root.path else {
                throw BanishError.unsafe("Outside the approved cleanup folders.")
            }
            return root

        case .preferences:
            let root = library.appendingPathComponent("Preferences")
            let byHost = root.appendingPathComponent("ByHost")
            guard name.hasSuffix(".plist"),
                  parent.path == root.path || parent.path == byHost.path else {
                throw BanishError.unsafe("Outside the approved cleanup folders.")
            }
            return parent.path == byHost.path ? byHost : root

        case .savedState:
            let root = library.appendingPathComponent("Saved Application State")
            guard parent.path == root.path,
                  name.hasSuffix(".savedState") else {
                throw BanishError.unsafe("Outside the approved cleanup folders.")
            }
            return root

        case .support:
            let root = library.appendingPathComponent("Application Support")
            guard parent.path == root.path else {
                throw BanishError.unsafe("Outside the approved cleanup folders.")
            }
            return root

        case .web:
            let http = library.appendingPathComponent("HTTPStorages")
            let webkit = library.appendingPathComponent("WebKit")
            if parent.path == http.path { return http }
            if parent.path == webkit.path { return webkit }
            throw BanishError.unsafe("Outside the approved cleanup folders.")

        default:
            throw BanishError.unsafe(
                "This kind of item is not eligible for cleanup."
            )
        }
    }

    public func validate(_ candidate: Candidate) throws {
        guard candidate.eligibility != .blocked else {
            throw BanishError.unsafe("This candidate is blocked.")
        }

        let root = try authorizedRoot(
            for: candidate.url,
            category: candidate.category
        )

        try FileSafety.verifyAncestors(of: candidate.url)

        let currentRoot = try FileSafety.identity(root)
        let current = try FileSafety.identity(candidate.url)

        guard currentRoot.sameObject(as: candidate.rootIdentity),
              current == candidate.identity,
              current.device == currentRoot.device else {
            throw BanishError.changed
        }

        if current.directory {
            try validateSubtree(candidate.url, device: current.device)
        }
    }

    /// A directory is a removal of its whole subtree. Refuse it when the subtree contains a
    /// symlink, a special file, another volume, or anything that cannot be inspected.
    public func validateSubtree(
        _ url: URL,
        device: UInt64,
        maxDepth: Int = 64
    ) throws {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [
            .isSymbolicLinkKey,
            .isDirectoryKey,
            .isRegularFileKey
        ]
        var unreadable = false

        guard let iterator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in
                unreadable = true
                return true
            }
        ) else {
            throw BanishError.unavailable("Unable to inspect this folder.")
        }

        let baseDepth = url.pathComponents.count

        for case let file as URL in iterator {
            try Task.checkCancellation()

            if file.pathComponents.count - baseDepth > maxDepth {
                iterator.skipDescendants()
                continue
            }

            if (try? file.resourceValues(forKeys: [.isSymbolicLinkKey])
                .isSymbolicLink) == true {
                throw BanishError.unsafe(
                    "This folder contains a symbolic link. Move it in Finder instead."
                )
            }

            var info = stat()
            let result = file.withUnsafeFileSystemRepresentation {
                path in
                guard let path else { return Int32(-1) }
                return Darwin.lstat(path, &info)
            }

            guard result == 0 else {
                throw BanishError.unavailable(
                    "A file in this folder could not be inspected."
                )
            }

            let type = info.st_mode & mode_t(S_IFMT)

            guard type == mode_t(S_IFREG) || type == mode_t(S_IFDIR) else {
                throw BanishError.unsafe(
                    "This folder contains an unsupported file type."
                )
            }

            guard UInt64(UInt32(bitPattern: info.st_dev)) == device else {
                throw BanishError.unsafe(
                    "This folder contains another volume."
                )
            }
        }

        if unreadable {
            throw BanishError.unavailable(
                "Some of this folder could not be inspected."
            )
        }
    }
}

public struct CleanupScanResult: Sendable {
    public let candidates: [Candidate]
    public let warnings: [String]
    public let notes: [String]

    public init(
        candidates: [Candidate],
        warnings: [String],
        notes: [String] = []
    ) {
        self.candidates = candidates
        self.warnings = warnings
        self.notes = notes
    }
}

private func measureSizes(
    _ urls: [URL],
    limit: Int = 4
) async -> [Int64?] {
    var results = [Int64?](repeating: nil, count: urls.count)
    var start = 0

    while start < urls.count {
        let end = min(start + limit, urls.count)

        await withTaskGroup(of: (Int, Int64?).self) { group in
            for index in start..<end {
                let url = urls[index]
                group.addTask {
                    (index, try? SizeCalculator.measure(url))
                }
            }

            for await (index, size) in group {
                results[index] = size
            }
        }

        start = end
    }

    return results
}

/// Junk Cleanup: immediate children of `~/Library/Caches` and `~/Library/Logs`.
/// No reviewed "always disposable" rule registry exists yet, so nothing is preselected —
/// every item is manual review only. Downloads is never enumerated.
public struct JunkScanner: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public func scan(
        installedBundleIDs: Set<String> = [],
        runningBundleIDs: Set<String> = []
    ) async -> CleanupScanResult {
        let cleanup = CleanupPolicy(policy: policy)
        let fm = FileManager.default
        let library = policy.library
        var warnings: [String] = []

        struct Raw {
            let url: URL
            let category: Category
            let confidence: Confidence
            let blocked: Bool
            let reason: String
        }

        var raw: [Raw] = []

        let cachesRoot = library.appendingPathComponent("Caches")

        if let info = try? FileSafety.identity(cachesRoot), info.directory {
            let entries = (try? fm.contentsOfDirectory(
                at: cachesRoot,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []

            for url in entries {
                let name = url.lastPathComponent

                if CleanupPolicy.protectedReason(name) != nil { continue }

                let shaped = CleanupPolicy.isIdentifierShaped(name)
                let installed = installedBundleIDs.contains(name)
                let running = runningBundleIDs.contains(name)

                let confidence: Confidence =
                    installed ? .high : (shaped ? .likely : .review)

                let reason: String

                if running {
                    reason = "The app that owns this cache is running. Quit it, then rescan."
                } else if installed {
                    reason = "Exact bundle identifier of an installed app. Caches are usually safe to remove; the app rebuilds them."
                } else if shaped {
                    reason = "Bundle-identifier-shaped name with no exact installed-app match. Review before removing."
                } else {
                    reason = "Not a bundle identifier. Review before removing."
                }

                raw.append(
                    Raw(
                        url: url,
                        category: .cache,
                        confidence: confidence,
                        blocked: running,
                        reason: reason
                    )
                )
            }
        } else if fm.fileExists(atPath: cachesRoot.path) {
            warnings.append("Caches could not be inspected.")
        }

        let logsRoot = library.appendingPathComponent("Logs")

        if let info = try? FileSafety.identity(logsRoot), info.directory {
            let entries = (try? fm.contentsOfDirectory(
                at: logsRoot,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []

            for url in entries {
                let name = url.lastPathComponent

                if CleanupPolicy.protectedReason(name) != nil { continue }

                let shaped = CleanupPolicy.isIdentifierShaped(name)
                let installed = installedBundleIDs.contains(name)
                let running = runningBundleIDs.contains(name)

                let confidence: Confidence =
                    installed ? .high : (shaped ? .likely : .review)

                let reason: String

                if running {
                    reason = "The app is running and may still be writing logs. Quit it, then rescan."
                } else if installed {
                    reason = "Log folder for an installed app. Removing logs only loses history."
                } else if shaped {
                    reason = "Bundle-identifier-shaped log folder with no exact installed-app match. Review before removing."
                } else {
                    reason = "Logs folder. Review before removing."
                }

                raw.append(
                    Raw(
                        url: url,
                        category: .logs,
                        confidence: confidence,
                        blocked: running,
                        reason: reason
                    )
                )
            }
        } else if fm.fileExists(atPath: logsRoot.path) {
            warnings.append("Logs could not be inspected.")
        }

        // Keep only items whose identity can be read as a regular file or folder.
        var usable: [(Raw, FileIdentity)] = []

        for item in raw {
            guard let identity = try? FileSafety.identity(item.url) else {
                continue
            }
            usable.append((item, identity))
        }

        let sizes = await measureSizes(usable.map { $0.0.url })

        var candidates: [Candidate] = []

        for (index, pair) in usable.enumerated() {
            let (item, identity) = pair

            do {
                let root = try cleanup.authorizedRoot(
                    for: item.url,
                    category: item.category
                )
                let rootIdentity = try FileSafety.identity(root)

                guard identity.device == rootIdentity.device else {
                    continue
                }

                candidates.append(
                    Candidate(
                        url: item.url,
                        category: item.category,
                        confidence: item.confidence,
                        eligibility: item.blocked ? .blocked : .manual,
                        reason: item.reason,
                        bytes: sizes[index],
                        identity: identity,
                        rootIdentity: rootIdentity,
                        bundleID: item.url.lastPathComponent,
                        appURL: item.url,
                        source: .junk
                    )
                )
            } catch {
                warnings.append(
                    "\(item.url.lastPathComponent) was skipped: \(error.localizedDescription)"
                )
            }
        }

        candidates.sort { left, right in
            switch (left.bytes, right.bytes) {
            case let (l?, r?) where l != r: return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                return left.url.lastPathComponent.localizedCaseInsensitiveCompare(
                    right.url.lastPathComponent
                ) == .orderedAscending
            }
        }

        return CleanupScanResult(
            candidates: candidates,
            warnings: Array(Set(warnings)).sorted(),
            notes: [
                "Nothing is preselected in Junk Cleanup. Tick what you want to move to Trash.",
                "Installers in Downloads are not offered: Banish never touches Downloads. Manage them in Finder."
            ]
        )
    }
}

public struct StorageEntry: Identifiable, Sendable {
    public var id: String { url.path }

    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let isPackage: Bool
    public let bytes: Int64?
    public let modified: Date?
    /// Non-nil only when the central cleanup policy would allow moving this item.
    public let candidate: Candidate?
    public let blockedReason: String?
}

public struct StorageListing: Sendable {
    public let directory: URL
    public let entries: [StorageEntry]
    public let warnings: [String]
}

public struct StorageScanError: LocalizedError {
    public let message: String

    public var errorDescription: String? { message }
}

/// Storage: read-mostly disk explorer. It measures sizes anywhere allowed, but only items
/// inside the cleanup roots (Caches, Logs, Preferences, Saved State, Application Support,
/// HTTPStorages, WebKit) can be moved to Trash, and then only one explicit item at a time.
public struct StorageScanner: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public static func prohibitedReason(
        _ url: URL,
        home: URL
    ) -> String? {
        let path = url.path
        let homePath = home.path

        if path == "/" {
            return "The filesystem root is not scanned."
        }

        // The user's own home is checked first so a home that itself lives
        // under /private (tests, managed accounts) stays scannable.
        if path == homePath || path.hasPrefix(homePath + "/") {
            let relative = path == homePath
                ? ""
                : String(path.dropFirst(homePath.count + 1))

            for blocked in ["Documents", "Desktop", "Downloads", "Keychains", ".Trash"] {
                if relative == blocked ||
                    relative.hasPrefix(blocked + "/") {
                    return "\(blocked) is protected: Banish never scans or removes it."
                }
            }

            if relative == "Library/Keychains" ||
                relative.hasPrefix("Library/Keychains/") {
                return "Keychains are protected."
            }

            return nil
        }

        let systemRoots = [
            "/System", "/usr", "/bin", "/sbin", "/private", "/Library",
            "/Applications", "/opt", "/cores", "/dev"
        ]

        for root in systemRoots
            where path == root || path.hasPrefix(root + "/") {
            return "System locations are not scanned."
        }

        if path == "/Users" || path == "/Volumes" {
            return "Choose a specific folder instead of a top-level container."
        }

        if path.hasPrefix("/Users/") {
            return "Other users' home folders are not scanned."
        }

        return nil
    }

    private func cleanupCategory(for directory: URL) -> Category? {
        let library = policy.library
        let map: [(Category, URL)] = [
            (.cache, library.appendingPathComponent("Caches")),
            (.logs, library.appendingPathComponent("Logs")),
            (.preferences, library.appendingPathComponent("Preferences")),
            (.preferences, library.appendingPathComponent("Preferences").appendingPathComponent("ByHost")),
            (.savedState, library.appendingPathComponent("Saved Application State")),
            (.support, library.appendingPathComponent("Application Support")),
            (.web, library.appendingPathComponent("HTTPStorages")),
            (.web, library.appendingPathComponent("WebKit"))
        ]

        return map.first {
            $0.1.path == directory.path
        }?.0
    }

    public func list(_ directory: URL) async throws -> StorageListing {
        let home = policy.home

        if let reason = Self.prohibitedReason(directory, home: home) {
            throw StorageScanError(message: reason)
        }

        let values = try? directory.resourceValues(
            forKeys: [.volumeIsLocalKey, .isDirectoryKey]
        )

        guard values?.isDirectory == true else {
            throw StorageScanError(message: "This is not a folder.")
        }

        if values?.volumeIsLocal == false {
            throw StorageScanError(message: "Network volumes are not scanned.")
        }

        try FileSafety.verifyAncestors(of: directory)
        _ = try FileSafety.identity(directory)

        let fm = FileManager.default
        let urls: [URL]

        do {
            urls = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [
                    .isDirectoryKey,
                    .isPackageKey,
                    .contentModificationDateKey,
                    .isSymbolicLinkKey
                ],
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw StorageScanError(
                message: "This folder could not be read. \(error.localizedDescription)"
            )
        }

        let cleanup = CleanupPolicy(policy: policy)
        let directoryCategory = cleanupCategory(for: directory)
        let warnings: [String] = []
        var items: [(URL, FileIdentity, Bool, Bool, Date?)] = []

        for url in urls {
            guard let values = try? url.resourceValues(
                forKeys: [
                    .isDirectoryKey,
                    .isPackageKey,
                    .contentModificationDateKey,
                    .isSymbolicLinkKey
                ]
            ) else { continue }

            if values.isSymbolicLink == true { continue }

            guard let identity = try? FileSafety.identity(url) else {
                continue
            }

            items.append(
                (
                    url,
                    identity,
                    values.isDirectory == true,
                    values.isPackage == true,
                    values.contentModificationDate
                )
            )
        }

        let sizes = await measureSizes(items.map { $0.0 })
        var entries: [StorageEntry] = []

        for (index, item) in items.enumerated() {
            let (url, identity, isDirectory, isPackage, modified) = item

            var candidate: Candidate? = nil
            var blockedReason: String? = nil

            if let category = directoryCategory {
                do {
                    let root = try cleanup.authorizedRoot(
                        for: url,
                        category: category
                    )
                    let rootIdentity = try FileSafety.identity(root)

                    guard identity.device == rootIdentity.device else {
                        blockedReason = "This item is on another volume."
                        entries.append(
                            StorageEntry(
                                url: url, name: url.lastPathComponent,
                                isDirectory: isDirectory, isPackage: isPackage,
                                bytes: sizes[index], modified: modified,
                                candidate: nil, blockedReason: blockedReason
                            )
                        )
                        continue
                    }

                    candidate = Candidate(
                        url: url,
                        category: category,
                        confidence: .high,
                        eligibility: .manual,
                        reason: "Inside an approved cleanup folder (\(category.rawValue)). Review before removing.",
                        bytes: sizes[index],
                        identity: identity,
                        rootIdentity: rootIdentity,
                        bundleID: url.lastPathComponent,
                        appURL: url,
                        source: .storage
                    )
                } catch {
                    blockedReason = error.localizedDescription
                }
            } else {
                blockedReason = "Read-only here: Banish only moves app caches and logs to Trash. Use Finder to manage this item."
            }

            entries.append(
                StorageEntry(
                    url: url,
                    name: url.lastPathComponent,
                    isDirectory: isDirectory,
                    isPackage: isPackage,
                    bytes: sizes[index],
                    modified: modified,
                    candidate: candidate,
                    blockedReason: blockedReason
                )
            )
        }

        entries.sort { left, right in
            switch (left.bytes, right.bytes) {
            case let (l?, r?) where l != r: return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                return left.name.localizedCaseInsensitiveCompare(right.name)
                    == .orderedAscending
            }
        }

        return StorageListing(
            directory: directory,
            entries: entries,
            warnings: warnings
        )
    }
}

/// Possible Leftovers: allowlisted Library items whose identifier matches no installed app.
/// Removal is allowed only when Banish's own uninstall history recorded removing that exact
/// bundle identifier. Everything else is shown as blocked evidence, never as a candidate.
public struct OrphanScanner: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public func scan(
        installedBundleIDs: Set<String>,
        frozenBundleIDs: [String: String],
        inventoryComplete: Bool
    ) async -> CleanupScanResult {
        let cleanup = CleanupPolicy(policy: policy)
        let library = policy.library
        let fm = FileManager.default
        let installedLower = Set(installedBundleIDs.map { $0.lowercased() })
        var frozenLower: [String: String] = [:]
        for (key, value) in frozenBundleIDs where frozenLower[key.lowercased()] == nil {
            frozenLower[key.lowercased()] = value
        }

        struct Raw {
            let url: URL
            let category: Category
            let token: String
        }

        var raws: [Raw] = []

        func children(of directory: URL) -> [URL] {
            guard (try? FileSafety.identity(directory))?.directory == true else {
                return []
            }
            return (try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
        }

        func add(
            in directory: URL,
            category: Category,
            transform: (String) -> String?
        ) {
            for url in children(of: directory) {
                let name = url.lastPathComponent

                if CleanupPolicy.protectedReason(name) != nil { continue }
                guard let token = transform(name),
                      CleanupPolicy.isIdentifierShaped(token) else {
                    continue
                }
                if token.lowercased().hasPrefix("com.apple.") ||
                    token.lowercased().hasPrefix("group.com.apple.") {
                    continue
                }
                raws.append(Raw(url: url, category: category, token: token))
            }
        }

        add(in: library.appendingPathComponent("Caches"), category: .cache) { $0 }
        add(in: library.appendingPathComponent("Logs"), category: .logs) { $0 }
        add(in: library.appendingPathComponent("HTTPStorages"), category: .web) { $0 }
        add(in: library.appendingPathComponent("WebKit"), category: .web) { $0 }

        add(
            in: library.appendingPathComponent("Preferences"),
            category: .preferences
        ) { name in
            guard name.hasSuffix(".plist") else { return nil }
            return String(name.dropLast(".plist".count))
        }

        add(
            in: library.appendingPathComponent("Preferences").appendingPathComponent("ByHost"),
            category: .preferences
        ) { name in
            guard name.hasSuffix(".plist") else { return nil }
            var token = String(name.dropLast(".plist".count))
            let parts = token.split(separator: ".")
            if parts.count >= 2,
               CleanupPolicy.looksLikeHostID(String(parts.last!)) {
                token = parts.dropLast().joined(separator: ".")
            }
            return token
        }

        add(
            in: library.appendingPathComponent("Saved Application State"),
            category: .savedState
        ) { name in
            guard name.hasSuffix(".savedState") else { return nil }
            return String(name.dropLast(".savedState".count))
        }

        // Application Support has no identifier convention; only exact frozen matches count.
        add(
            in: library.appendingPathComponent("Application Support"),
            category: .support
        ) { name in
            frozenBundleIDs[name] != nil ? name : nil
        }

        var seen = Set<String>()
        var unique: [Raw] = []
        for raw in raws where seen.insert(raw.url.path).inserted {
            unique.append(raw)
        }

        struct Picked {
            let raw: Raw
            let confidence: Confidence
            let eligibility: Eligibility
            let reason: String
        }

        var picked: [Picked] = []

        for raw in unique {
            // Still installed (exact or case-insensitive conflict) -> not an orphan.
            if installedBundleIDs.contains(raw.token) { continue }
            if installedLower.contains(raw.token.lowercased()) { continue }

            if let app = frozenBundleIDs[raw.token] ?? frozenLower[raw.token.lowercased()] {
                if inventoryComplete {
                    picked.append(
                        Picked(
                            raw: raw,
                            confidence: .high,
                            eligibility: .manual,
                            reason: "Banish previously removed \(app) and recorded \(raw.token). No matching app is installed now. Review before removing."
                        )
                    )
                } else {
                    picked.append(
                        Picked(
                            raw: raw,
                            confidence: .high,
                            eligibility: .blocked,
                            reason: "Banish previously removed \(app), but the installed-app inventory is incomplete, so leftovers cannot be verified."
                        )
                    )
                }
                continue
            }

            // Identifier-shaped but no history: evidence only, never removable.
            let dots = raw.token.filter { $0 == "." }.count
            if raw.category != .support, dots >= 2 {
                picked.append(
                    Picked(
                        raw: raw,
                        confidence: .review,
                        eligibility: .blocked,
                        reason: "No installed app matches this identifier and Banish has no record of removing it. Insufficient attribution."
                    )
                )
            }
        }

        let sizes = await measureSizes(picked.map { $0.raw.url })
        var candidates: [Candidate] = []
        var warnings: [String] = []

        for (index, item) in picked.enumerated() {
            let raw = item.raw

            guard let identity = try? FileSafety.identity(raw.url) else {
                continue
            }

            do {
                let root = try cleanup.authorizedRoot(
                    for: raw.url,
                    category: raw.category
                )
                let rootIdentity = try FileSafety.identity(root)

                guard identity.device == rootIdentity.device else { continue }

                candidates.append(
                    Candidate(
                        url: raw.url,
                        category: raw.category,
                        confidence: item.confidence,
                        eligibility: item.eligibility,
                        reason: item.reason,
                        bytes: sizes[index],
                        identity: identity,
                        rootIdentity: rootIdentity,
                        bundleID: raw.token,
                        appURL: raw.url,
                        source: .orphan
                    )
                )
            } catch {
                warnings.append(
                    "\(raw.url.lastPathComponent) was skipped: \(error.localizedDescription)"
                )
            }
        }

        candidates.sort { left, right in
            if left.eligibility == .manual && right.eligibility != .manual {
                return true
            }
            if right.eligibility == .manual && left.eligibility != .manual {
                return false
            }
            switch (left.bytes, right.bytes) {
            case let (l?, r?) where l != r: return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                return left.url.lastPathComponent.localizedCaseInsensitiveCompare(
                    right.url.lastPathComponent
                ) == .orderedAscending
            }
        }

        return CleanupScanResult(
            candidates: candidates,
            warnings: Array(Set(warnings)).sorted(),
            notes: inventoryComplete
                ? []
                : ["Installed-app coverage is incomplete, so leftover removal is disabled until every application folder can be inspected."]
        )
    }
}
