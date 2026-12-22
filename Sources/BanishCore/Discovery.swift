import Foundation
import CoreServices
import Darwin

public enum SizeCalculator {
    /// Allocated bytes on disk. Never follows symlinks or crosses volumes.
    /// A partial estimate is returned; it throws only when nothing could be read.
    public static func measure(_ url: URL) throws -> Int64 {
        _ = try FileSafety.identity(url)

        guard let root = strdup(url.path) else {
            throw BanishError.unavailable("Size is unavailable.")
        }
        defer { free(root) }

        var paths: [UnsafeMutablePointer<CChar>?] = [root, nil]

        // fts is several times faster than FileManager's enumerator on app bundles.
        guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else {
            throw BanishError.unavailable("Unable to enumerate this folder.")
        }
        defer { fts_close(tree) }

        var total: Int64 = 0
        var counted = 0
        var visited = 0
        var incomplete = false
        var hardLinks = Set<UInt64>()

        while let entry = fts_read(tree) {
            visited += 1
            if visited % 512 == 0 { try Task.checkCancellation() }

            switch Int32(entry.pointee.fts_info) {
            case FTS_F:
                let info = entry.pointee.fts_statp.pointee
                if info.st_nlink > 1, !hardLinks.insert(UInt64(info.st_ino)).inserted {
                    continue
                }
                total += Int64(info.st_blocks) * 512
                counted += 1
            case FTS_DNR, FTS_ERR, FTS_NS:
                incomplete = true
            default:
                break
            }
        }

        guard counted > 0 || !incomplete else {
            throw BanishError.unavailable("Some content could not be measured.")
        }

        return total
    }

    /// Sizes many items concurrently, reporting each as it finishes. Cancellable.
    public static func measureEach(
        _ urls: [URL],
        limit: Int = 6,
        onResult: (Int, Int64?) async -> Void
    ) async {
        await withTaskGroup(of: (Int, Int64?).self) { group in
            var next = 0
            func add() {
                guard next < urls.count, !Task.isCancelled else { return }
                let index = next
                next += 1
                group.addTask { (index, try? measure(urls[index])) }
            }
            for _ in 0..<limit { add() }
            for await (index, size) in group {
                await onResult(index, size)
                add()
            }
        }
    }

    public static func measureAll(_ urls: [URL]) async -> [Int64?] {
        var results = [Int64?](repeating: nil, count: urls.count)
        await measureEach(urls) { results[$0] = $1 }
        return results
    }
}

public struct AppDiscovery: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public struct Metadata: Sendable {
        public let id: String
        public let name: String
        public let version: String
        public let names: Set<String>
    }

    public static func metadata(at url: URL) throws -> Metadata {
        let plist = url.appendingPathComponent("Contents/Info.plist")

        try FileSafety.verifyAncestors(of: plist)

        guard try !FileSafety.identity(plist).directory else {
            throw BanishError.unsafe("Invalid application metadata.")
        }

        let data = try Data(contentsOf: plist)

        guard data.count <= 4_000_000,
              let dictionary = try PropertyListSerialization
                .propertyList(from: data, options: [], format: nil) as? [String: Any],
              let id = dictionary["CFBundleIdentifier"] as? String else {
            throw BanishError.unsafe("Missing bundle identifier.")
        }

        let file = url.deletingPathExtension().lastPathComponent
        let display = dictionary["CFBundleDisplayName"] as? String
        let short = dictionary["CFBundleName"] as? String

        return Metadata(
            id: id,
            name: display ?? short ?? file,
            version: dictionary["CFBundleShortVersionString"] as? String ??
                dictionary["CFBundleVersion"] as? String ?? "Unknown",
            names: Set([display, short, file].compactMap { $0 }.filter { !$0.isEmpty })
        )
    }

    /// Identifiers of code shipped inside the bundle (login items, XPC services,
    /// helpers, extensions) that belong to the same vendor.
    private func helperIDs(inside app: URL, parentID: String) -> Set<String> {
        let folders = [
            "Contents/Library/LoginItems", "Contents/XPCServices",
            "Contents/Helpers", "Contents/PlugIns"
        ]
        let vendor = PathPolicy.vendor(of: parentID)
        var ids = Set<String>()

        for folder in folders {
            let urls = (try? FileManager.default.contentsOfDirectory(
                at: app.appendingPathComponent(folder),
                includingPropertiesForKeys: nil
            )) ?? []

            for url in urls.prefix(100) {
                guard ["app", "xpc", "appex"].contains(url.pathExtension.lowercased()),
                      let id = try? Self.metadata(at: url).id,
                      PathPolicy.vendor(of: id) == vendor,
                      id != parentID,
                      policy.permittedBundleID(id) else { continue }
                ids.insert(id)
            }
        }

        return ids
    }

    private func app(at url: URL, system: Bool) throws -> InstalledApp? {
        let identity = try FileSafety.identity(url)
        guard identity.directory else { return nil }

        let meta = try Self.metadata(at: url)
        let isBanish = url.lastPathComponent.lowercased() == "banish.app" ||
            url.standardizedFileURL.path == Bundle.main.bundleURL.standardizedFileURL.path

        return InstalledApp(
            name: meta.name,
            bundleID: meta.id,
            version: meta.version,
            url: url,
            bytes: nil,
            protected: system || isBanish || !policy.permittedBundleID(meta.id),
            identity: identity,
            helperIDs: helperIDs(inside: url, parentID: meta.id),
            names: meta.names,
            lastUsed: MDItemCreate(nil, url.path as CFString).flatMap {
                MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date
            }
        )
    }

    /// Lists apps without measuring them, so the list appears at once.
    /// Looks in each root and one folder below it (vendor folders, Utilities).
    public func load() throws -> InventoryResult {
        var apps: [InstalledApp] = []
        var warnings = Set<String>()

        func visit(_ folder: URL, system: Bool, depth: Int) throws {
            let contents = try FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey],
                options: [.skipsHiddenFiles]
            )

            for url in contents {
                try Task.checkCancellation()

                let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
                // Symlinked stubs (Safari) are managed by the system.
                if values?.isSymbolicLink == true { continue }

                do {
                    if url.pathExtension.lowercased() == "app" {
                        if let found = try app(at: url, system: system) { apps.append(found) }
                    } else if depth == 0, values?.isDirectory == true {
                        try visit(url, system: system, depth: 1)
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // iPhone and iPad apps keep their plist elsewhere; Launch Services knows them.
                    if FileManager.default.fileExists(atPath: url.appendingPathComponent("Wrapper").path) {
                        continue
                    }
                    warnings.insert("\(url.lastPathComponent) could not be inspected.")
                }
            }
        }

        let roots = policy.applicationRoots.map { ($0, false) } +
            policy.systemApplicationRoots.map { ($0, true) }

        for (root, system) in roots {
            do {
                try FileSafety.verifyAncestors(of: root)
                try visit(root, system: system, depth: 0)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as POSIXError where error.code == .ENOENT {
                continue
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                continue
            } catch {
                warnings.insert("Could not inspect \(root.lastPathComponent).")
            }
        }

        apps.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        return InventoryResult(apps: apps, warnings: warnings.sorted())
    }
}
