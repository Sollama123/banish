import Foundation
import Darwin

public enum FileSafety {
    /// Absolute, no `.`/`..` components and no empty components. Unlike
    /// `standardizedFileURL`, this never rewrites `/private/var` to `/var`
    /// (which would hide the `/var` symlink from `verifyAncestors`).
    public static func isCanonicalPath(_ url: URL) -> Bool {
        guard url.isFileURL, url.path.hasPrefix("/") else { return false }

        let components = url.pathComponents
        return !components.contains(".") &&
            !components.contains("..") &&
            !url.path.contains("//")
    }

    public static func identity(_ url: URL) throws -> FileIdentity {
        guard url.isFileURL else {
            throw BanishError.unsafe("Not a local filesystem URL.")
        }

        var info = stat()

        let result = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return Darwin.lstat(path, &info)
        }

        guard result == 0 else {
            throw POSIXError(
                POSIXErrorCode(rawValue: errno) ?? .EIO
            )
        }

        let type = info.st_mode & mode_t(S_IFMT)

        guard type == mode_t(S_IFREG) ||
              type == mode_t(S_IFDIR) else {
            throw BanishError.unsafe(
                "Symbolic links and special files are not eligible."
            )
        }

        guard type == mode_t(S_IFDIR) || info.st_nlink == 1 else {
            throw BanishError.unsafe(
                "Hard-linked files require separate review."
            )
        }

        return FileIdentity(
            device: UInt64(UInt32(bitPattern: info.st_dev)),
            inode: UInt64(info.st_ino),
            birthSeconds: Int64(info.st_birthtimespec.tv_sec),
            birthNanos: Int64(info.st_birthtimespec.tv_nsec),
            modifiedSeconds: Int64(info.st_mtimespec.tv_sec),
            modifiedNanos: Int64(info.st_mtimespec.tv_nsec),
            directory: type == mode_t(S_IFDIR)
        )
    }

    public static func verifyAncestors(
        of url: URL
    ) throws {
        guard isCanonicalPath(url) else {
            throw BanishError.unsafe("Invalid filesystem path.")
        }

        var current = url.deletingLastPathComponent()

        while current.path != "/" {
            let info = try identity(current)

            guard info.directory else {
                throw BanishError.unsafe(
                    "A parent directory is no longer safe."
                )
            }

            let next = current.deletingLastPathComponent()

            guard next.path != current.path else {
                throw BanishError.unsafe("Invalid parent path.")
            }

            current = next
        }
    }

    public static func verifyVacant(_ url: URL) throws {
        var info = stat()

        let result = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return Int32(-1) }
            return Darwin.lstat(path, &info)
        }

        if result == 0 {
            throw BanishError.occupied
        }

        guard errno == ENOENT else {
            throw BanishError.unsafe(
                "Unable to verify that the destination is vacant."
            )
        }
    }
}

public struct PathPolicy: Sendable {
    public let home: URL
    public let applicationRoots: [URL]
    /// Listed for completeness, always protected.
    public let systemApplicationRoots: [URL]
    /// The machine-wide Library and installer receipts: read only, never moved.
    public let systemLibrary: URL
    public let receipts: URL

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        applicationRoots: [URL]? = nil,
        systemApplicationRoots: [URL]? = nil,
        systemLibrary: URL? = nil,
        receipts: URL? = nil
    ) {
        // Injecting a home (tests, previews) must never fall back to real system folders.
        let isReal = applicationRoots == nil
        let none = home.appendingPathComponent("no-system")
        self.home = home
        self.applicationRoots = applicationRoots ?? [
            URL(fileURLWithPath: "/Applications"),
            home.appendingPathComponent("Applications")
        ]
        self.systemApplicationRoots = systemApplicationRoots ??
            (isReal ? [URL(fileURLWithPath: "/System/Applications")] : [])
        self.systemLibrary = systemLibrary ??
            (isReal ? URL(fileURLWithPath: "/Library") : none)
        self.receipts = receipts ??
            (isReal ? URL(fileURLWithPath: "/var/db/receipts") : none)
    }

    public var library: URL {
        home.appendingPathComponent("Library")
    }

    public var roots: [(Category, URL)] {
        let folders: [(Category, String)] = [
            (.cache, "Caches"),
            (.preferences, "Preferences"),
            (.preferences, "Preferences/ByHost"),
            (.logs, "Logs"),
            (.support, "Application Support"),
            (.containers, "Containers"),
            (.groups, "Group Containers"),
            (.savedState, "Saved Application State"),
            (.web, "HTTPStorages"),
            (.web, "WebKit"),
            (.launchAgents, "LaunchAgents")
        ]
        return folders.map { ($0.0, library.appendingPathComponent($0.1)) }
    }

    /// The first two components of a reverse-DNS identifier.
    public static func vendor(of id: String) -> String {
        id.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }

    public func permittedBundleID(_ id: String) -> Bool {
        let lower = id.lowercased()

        guard !lower.hasPrefix("com.apple."),
              lower != "com.apple",
              lower != "com.sollama123.banish",
              id.count <= 200 else {
            return false
        }

        return Self.isIdentifierShaped(id)
    }

    public static func isIdentifierShaped(_ name: String) -> Bool {
        name.count <= 200 &&
        name.range(
            of: #"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$"#,
            options: .regularExpression
        ) != nil
    }

    public static func isProtectedName(_ name: String) -> Bool {
        let lower = name.lowercased()

        return name.hasPrefix(".") ||
            lower == "com.apple" ||
            lower.hasPrefix("com.apple.") ||
            lower.hasPrefix("group.com.apple.") ||
            lower.contains(".com.apple.") ||
            lower.hasPrefix("com.sollama123.banish") ||
            ["banish", "banish.app", "mobilesync", "crashreporter",
             "diagnosticreports", "byhost", "utilities"].contains(lower)
    }

    /// The only folders anything may be moved from, or put back into.
    public func authorizedRoot(for url: URL, category: Category) throws -> URL {
        guard FileSafety.isCanonicalPath(url) else {
            throw BanishError.unsafe("Invalid filesystem path.")
        }

        let parent = url.deletingLastPathComponent()
        let grandparent = parent.deletingLastPathComponent()

        guard !Self.isProtectedName(url.lastPathComponent) else {
            throw BanishError.unsafe("This item is protected.")
        }

        if category == .application {
            // Directly in an application folder, or one vendor folder below it.
            guard url.pathExtension.lowercased() == "app",
                  applicationRoots.contains(where: { $0.path == parent.path }) ||
                  (parent.pathExtension.lowercased() != "app" &&
                   applicationRoots.contains(where: { $0.path == grandparent.path })) else {
                throw BanishError.unsafe(
                    "Applications must be inside an Applications folder."
                )
            }
            return parent
        }

        for (kind, root) in roots where kind == category {
            // Logs may also sit one vendor folder deep (records from 0.1).
            if root.path == parent.path ||
                (category == .logs && root.path == grandparent.path) {
                return root
            }
        }

        throw BanishError.unsafe("Outside the approved Library folders.")
    }

    public func validate(_ candidate: Candidate) throws {
        guard candidate.eligibility != .blocked else {
            throw BanishError.unsafe("This candidate is blocked.")
        }

        if candidate.source == .uninstaller, !permittedBundleID(candidate.bundleID) {
            throw BanishError.unsafe("Protected or unsupported application identity.")
        }

        let root = try authorizedRoot(for: candidate.url, category: candidate.category)

        try FileSafety.verifyAncestors(of: candidate.url)

        let currentRoot = try FileSafety.identity(root)
        let current = try FileSafety.identity(candidate.url)

        guard currentRoot.sameObject(as: candidate.rootIdentity),
              current == candidate.identity,
              current.device == currentRoot.device else {
            throw BanishError.changed
        }

        if candidate.category == .application {
            guard current.directory,
                  (try? AppDiscovery.metadata(at: candidate.url))?.id == candidate.bundleID else {
                throw BanishError.changed
            }
        }
    }
}
