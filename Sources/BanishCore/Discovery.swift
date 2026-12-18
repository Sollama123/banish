import Foundation

public enum SizeCalculator {
    public static func measure(_ url: URL) throws -> Int64 {
        let fm = FileManager.default
        let initial = try FileSafety.identity(url)

        if !initial.directory {
            let values = try url.resourceValues(
                forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]
            )

            guard let size = values.totalFileAllocatedSize ??
                    values.fileSize else {
                throw BanishError.unavailable("Size is unavailable.")
            }

            return Int64(size)
        }

        let keys: [URLResourceKey] = [
            .isSymbolicLinkKey,
            .isDirectoryKey,
            .totalFileAllocatedSizeKey,
            .fileSizeKey,
            .isUbiquitousItemKey
        ]

        var incomplete = false
        var total: Int64 = 0
        var counted = 0
        var visitedInodes = Set<InodeKey>()

        guard let iterator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in
                incomplete = true
                return true
            }
        ) else {
            throw BanishError.unavailable(
                "Unable to enumerate this folder."
            )
        }

        for case let file as URL in iterator {
            try Task.checkCancellation()

            do {
                let values = try file.resourceValues(
                    forKeys: Set(keys)
                )

                if values.isSymbolicLink == true {
                    iterator.skipDescendants()
                    continue
                }

                if values.isUbiquitousItem == true {
                    iterator.skipDescendants()
                    incomplete = true
                    continue
                }

                // Size measurement only needs type, device and inode. It must
                // not use FileSafety.identity here: app bundles legitimately
                // contain hard-linked files, which are ineligible for removal
                // but still count toward the bundle's size.
                var info = stat()

                let result = file.withUnsafeFileSystemRepresentation {
                    path in
                    guard let path else { return Int32(-1) }
                    return Darwin.lstat(path, &info)
                }

                guard result == 0 else {
                    incomplete = true
                    iterator.skipDescendants()
                    continue
                }

                let type = info.st_mode & mode_t(S_IFMT)

                guard type == mode_t(S_IFREG) ||
                      type == mode_t(S_IFDIR) else {
                    continue
                }

                let device = UInt64(UInt32(bitPattern: info.st_dev))

                guard device == initial.device else {
                    iterator.skipDescendants()
                    incomplete = true
                    continue
                }

                guard type == mode_t(S_IFREG) else { continue }

                if info.st_nlink > 1 {
                    let key = InodeKey(
                        device: device,
                        inode: UInt64(info.st_ino)
                    )

                    guard visitedInodes.insert(key).inserted else {
                        continue
                    }
                }

                if let size = values.totalFileAllocatedSize ??
                        values.fileSize {
                    let sum = total.addingReportingOverflow(
                        Int64(size)
                    )

                    guard !sum.overflow else {
                        throw BanishError.unavailable(
                            "The estimated size is too large."
                        )
                    }

                    total = sum.partialValue
                    counted += 1
                } else {
                    incomplete = true
                }
            } catch {
                incomplete = true
                iterator.skipDescendants()
            }
        }

        // A partial estimate is still useful; only refuse when nothing at all
        // could be measured (for example a protected system app).
        guard counted > 0 || !incomplete else {
            throw BanishError.unavailable(
                "Some content could not be measured."
            )
        }

        return total
    }

    private struct InodeKey: Hashable {
        let device: UInt64
        let inode: UInt64
    }
}

public struct AppDiscovery: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public static func metadata(
        at url: URL
    ) throws -> (id: String, name: String, version: String) {
        let plist = url
            .appendingPathComponent("Contents")
            .appendingPathComponent("Info.plist")

        try FileSafety.verifyAncestors(of: plist)

        let file = try FileSafety.identity(plist)

        guard !file.directory else {
            throw BanishError.unsafe("Invalid application metadata.")
        }

        let data = try Data(contentsOf: plist)

        guard data.count <= 4_000_000,
              let dictionary = try PropertyListSerialization
                .propertyList(
                    from: data,
                    options: [],
                    format: nil
                ) as? [String: Any],
              let id = dictionary["CFBundleIdentifier"] as? String else {
            throw BanishError.unsafe("Missing bundle identifier.")
        }

        let name =
            dictionary["CFBundleDisplayName"] as? String ??
            dictionary["CFBundleName"] as? String ??
            url.deletingPathExtension().lastPathComponent

        let version =
            dictionary["CFBundleShortVersionString"] as? String ??
            dictionary["CFBundleVersion"] as? String ??
            "Unknown"

        return (id, name, version)
    }

    private func helperIDs(
        inside app: URL,
        parentID: String
    ) -> Set<String> {
        let relativeRoots = [
            "Contents/Library/LoginItems",
            "Contents/XPCServices"
        ]

        var ids = Set<String>()

        for relative in relativeRoots {
            let root = app.appendingPathComponent(relative)

            guard (try? FileSafety.verifyAncestors(of: root)) != nil,
                  (try? FileSafety.identity(root))?.directory == true,
                  let urls = try? FileManager.default.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: nil
                  ) else {
                continue
            }

            for url in urls.prefix(100) {
                guard ["app", "xpc"].contains(
                    url.pathExtension.lowercased()
                ),
                let metadata = try? Self.metadata(at: url),
                metadata.id.hasPrefix(parentID + "."),
                policy.permittedBundleID(metadata.id) else {
                    continue
                }

                ids.insert(metadata.id)
            }
        }

        return ids
    }

    public func load() throws -> InventoryResult {
        var apps: [InstalledApp] = []
        var warnings: [String] = []

        let roots = policy.applicationRoots + [
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities")
        ]

        for root in roots {
            try Task.checkCancellation()

            do {
                try FileSafety.verifyAncestors(of: root)

                guard try FileSafety.identity(root).directory else {
                    continue
                }

                let contents = try FileManager.default
                    .contentsOfDirectory(
                        at: root,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )

                for url in contents {
                    try Task.checkCancellation()

                    guard url.pathExtension.lowercased() == "app" else {
                        continue
                    }

                    do {
                        // Symlinked app stubs (for example /Applications/Safari.app
                        // on newer macOS) are managed by the system, not removable
                        // candidates. Skip them quietly.
                        if (try? url.resourceValues(
                            forKeys: [.isSymbolicLinkKey]
                        ).isSymbolicLink) == true {
                            continue
                        }

                        let identity = try FileSafety.identity(url)

                        guard identity.directory else { continue }

                        let meta = try Self.metadata(at: url)

                        let protected =
                            !policy.applicationRoots.contains(
                                where: { $0.path == root.path }
                            ) ||
                            !policy.permittedBundleID(meta.id) ||
                            url.lastPathComponent.lowercased() == "banish.app" ||
                            url.standardizedFileURL.path ==
                                Bundle.main.bundleURL.standardizedFileURL.path

                        let bytes: Int64?

                        do {
                            bytes = try SizeCalculator.measure(url)
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            bytes = nil
                        }

                        apps.append(
                            InstalledApp(
                                name: meta.name,
                                bundleID: meta.id,
                                version: meta.version,
                                url: url,
                                bytes: bytes,
                                protected: protected,
                                identity: identity,
                                helperIDs: helperIDs(
                                    inside: url,
                                    parentID: meta.id
                                )
                            )
                        )
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        warnings.append(
                            "\(url.lastPathComponent) could not be inspected."
                        )
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as POSIXError where error.code == .ENOENT {
                continue
            } catch {
                warnings.append(
                    "Could not inspect \(root.lastPathComponent)."
                )
            }
        }

        apps.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name)
                == .orderedAscending
        }

        return InventoryResult(
            apps: apps,
            warnings: Array(Set(warnings)).sorted()
        )
    }
}
