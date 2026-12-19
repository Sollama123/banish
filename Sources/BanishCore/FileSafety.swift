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

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        applicationRoots: [URL]? = nil
    ) {
        self.home = home
        self.applicationRoots = applicationRoots ?? [
            URL(fileURLWithPath: "/Applications"),
            home.appendingPathComponent("Applications")
        ]
    }

    public var library: URL {
        home.appendingPathComponent("Library")
    }

    public var roots: [(Category, URL)] {
        [
            (.cache, library.appendingPathComponent("Caches")),
            (.preferences, library.appendingPathComponent("Preferences")),
            (.preferences, library.appendingPathComponent("Preferences").appendingPathComponent("ByHost")),
            (.logs, library.appendingPathComponent("Logs")),
            (.support, library.appendingPathComponent("Application Support")),
            (.containers, library.appendingPathComponent("Containers")),
            (.groups, library.appendingPathComponent("Group Containers")),
            (.savedState, library.appendingPathComponent("Saved Application State")),
            (.web, library.appendingPathComponent("HTTPStorages")),
            (.web, library.appendingPathComponent("WebKit")),
            (.launchAgents, library.appendingPathComponent("LaunchAgents"))
        ]
    }

    public func permittedBundleID(_ id: String) -> Bool {
        let lower = id.lowercased()

        guard !lower.hasPrefix("com.apple."),
              lower != "com.apple",
              lower != "com.sollama123.banish",
              id.count <= 200 else {
            return false
        }

        return id.range(
            of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#,
            options: .regularExpression
        ) != nil
    }

    public func authorizedRoot(
        for url: URL,
        category: Category,
        bundleID: String
    ) throws -> URL {
        guard permittedBundleID(bundleID),
              FileSafety.isCanonicalPath(url) else {
            throw BanishError.unsafe(
                "Protected or unsupported application identity."
            )
        }

        let parent = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        let lower = name.lowercased()

        guard !lower.hasPrefix("com.apple."),
              !lower.hasPrefix("group.com.apple."),
              lower != "banish",
              lower != "banish.app",
              lower != "mobilesync",
              lower != "crashreporter",
              lower != "utilities",
              lower != "com.sollama123.banish",
              !lower.hasPrefix("com.sollama123.banish."),
              !name.hasPrefix(".") else {
            throw BanishError.unsafe("This item is protected.")
        }

        if category == .application {
            guard url.pathExtension.lowercased() == "app",
                  let root = applicationRoots.first(
                    where: { $0.path == parent.path }
                  ) else {
                throw BanishError.unsafe(
                    "Applications must be directly inside an approved folder."
                )
            }
            return root
        }

        guard category != .groups,
              category != .containers else {
            throw BanishError.unsafe(
                "Container ownership has not been verified."
            )
        }

        guard let root = roots.first(where: {
            $0.0 == category && $0.1.path == parent.path
        })?.1 else {
            throw BanishError.unsafe(
                "Outside the approved Library folders."
            )
        }

        return root
    }

    public func validate(_ candidate: Candidate) throws {
        guard candidate.eligibility != .blocked else {
            throw BanishError.unsafe("This candidate is blocked.")
        }

        let root = try authorizedRoot(
            for: candidate.url,
            category: candidate.category,
            bundleID: candidate.bundleID
        )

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
                  let metadata = try? AppDiscovery.metadata(
                    at: candidate.url
                  ),
                  metadata.id == candidate.bundleID else {
                throw BanishError.changed
            }
        }
    }
}
