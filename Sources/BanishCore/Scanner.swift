import Foundation

public struct Match: Sendable {
    public let confidence: Confidence
    public let eligibility: Eligibility
    public let reason: String
}

public enum Matcher {
    public static func classify(
        filename: String,
        bundleID: String,
        appName: String,
        category: Category
    ) -> Match? {
        guard PathPolicy().permittedBundleID(bundleID) else {
            return nil
        }

        let lower = filename.lowercased()

        guard !lower.hasPrefix("com.apple."),
              !lower.hasPrefix("group.com.apple."),
              !lower.hasPrefix("com.sollama123.banish"),
              lower != "banish",
              lower != "mobilesync",
              lower != "crashreporter",
              !filename.hasPrefix(".") else {
            return nil
        }

        if category == .launchAgents {
            if filename == bundleID + ".plist" {
                return Match(
                    confidence: .high,
                    eligibility: .manual,
                    reason: "Exact bundle identifier match. Banish stops this background agent before moving its plist."
                )
            }

            if filename.hasPrefix(bundleID + "."),
               filename.hasSuffix(".plist") {
                return Match(
                    confidence: .likely,
                    eligibility: .manual,
                    reason: "The name starts with the app's bundle identifier. Verify this background agent belongs to the app."
                )
            }

            return nil
        }

        let expected: String

        switch category {
        case .preferences:
            expected = bundleID + ".plist"
        case .savedState:
            expected = bundleID + ".savedState"
        case .groups:
            expected = "group." + bundleID
        default:
            expected = bundleID
        }

        if filename == expected {
            if category == .groups || category == .containers {
                return Match(
                    confidence: .high,
                    eligibility: .blocked,
                    reason: "Identifier matches, but exclusive container ownership is unverified."
                )
            }

            let lowRisk: Set<Category> = [.cache, .logs]

            return Match(
                confidence: .high,
                eligibility: lowRisk.contains(category)
                    ? .standard : .manual,
                reason: lowRisk.contains(category)
                    ? "Exact bundle identifier match."
                    : "Exact identifier match. May contain personal data or settings."
            )
        }

        if category == .preferences,
           filename.hasPrefix(bundleID + "."),
           filename.hasSuffix(".plist") {
            return Match(
                confidence: .likely,
                eligibility: .manual,
                reason: "The app's bundle identifier prefixes this preference file (ByHost or helper). Review before selecting."
            )
        }

        let generic: Set<String> = [
            "app", "apps", "data", "media", "cache",
            "caches", "logs", "helper", "shared",
            "system", "apple", "user", "users",
            "library", "documents", "backup", "backups",
            "application support", "preferences",
            "mobileSync".lowercased(), "banish"
        ]

        guard [.support, .cache, .logs].contains(category),
              appName.count >= 4,
              !generic.contains(appName.lowercased()),
              filename == appName else {
            return nil
        }

        return Match(
            confidence: .likely,
            eligibility: .manual,
            reason: "Application name matches. Ownership is not certain; review before selecting."
        )
    }
}

public struct FootprintScanner: Sendable {
    public let policy: PathPolicy

    public init(policy: PathPolicy = PathPolicy()) {
        self.policy = policy
    }

    public func scan(
        _ app: InstalledApp,
        inventory: [InstalledApp]
    ) throws -> ScanResult {
        guard !app.protected else {
            throw BanishError.unsafe(
                "This application is protected."
            )
        }

        let appRoot = try policy.authorizedRoot(
            for: app.url,
            category: .application,
            bundleID: app.bundleID
        )

        try FileSafety.verifyAncestors(of: app.url)

        guard try FileSafety.identity(app.url) == app.identity,
              try AppDiscovery.metadata(at: app.url).id ==
                app.bundleID else {
            throw BanishError.changed
        }

        var results = [
            Candidate(
                url: app.url,
                category: .application,
                confidence: .high,
                eligibility: .standard,
                reason: "The application bundle you selected.",
                bytes: app.bytes,
                identity: app.identity,
                rootIdentity: try FileSafety.identity(appRoot),
                bundleID: app.bundleID,
                appURL: app.url
            )
        ]

        var warnings: [String] = []

        let duplicateID = inventory.contains {
            $0.bundleID == app.bundleID &&
            $0.url.path != app.url.path
        }

        if duplicateID {
            warnings.append(
                "Another installation uses this identifier. Associated data is blocked."
            )
        }

        for (category, root) in policy.roots {
            try Task.checkCancellation()

            do {
                try FileSafety.verifyAncestors(of: root)

                let rootInfo = try FileSafety.identity(root)

                guard rootInfo.directory else { continue }

                let entries = try FileManager.default
                    .contentsOfDirectory(
                        at: root,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )

                for url in entries {
                    try Task.checkCancellation()

                    guard let match = Matcher.classify(
                        filename: url.lastPathComponent,
                        bundleID: app.bundleID,
                        appName: app.name,
                        category: category
                    ) else {
                        continue
                    }

                    do {
                        let identity = try FileSafety.identity(url)

                        guard identity.device == rootInfo.device else {
                            warnings.append(
                                "A mounted item in \(category.rawValue) was skipped."
                            )
                            continue
                        }

                        let blocked =
                            duplicateID ||
                            match.eligibility == .blocked

                        let bytes: Int64?

                        if blocked {
                            bytes = nil
                        } else {
                            do {
                                bytes = try SizeCalculator.measure(url)
                            } catch is CancellationError {
                                throw CancellationError()
                            } catch {
                                bytes = nil
                                warnings.append(
                                    "Some \(category.rawValue) sizes are unavailable."
                                )
                            }
                        }

                        let candidate = Candidate(
                            url: url,
                            category: category,
                            confidence: match.confidence,
                            eligibility: blocked
                                ? .blocked : match.eligibility,
                            reason: duplicateID
                                ? "Another installed app uses this identifier."
                                : match.reason,
                            bytes: bytes,
                            identity: identity,
                            rootIdentity: rootInfo,
                            bundleID: app.bundleID,
                            appURL: app.url
                        )

                        if !blocked {
                            try policy.validate(candidate)
                        }

                        results.append(candidate)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        warnings.append(
                            "An unsafe or unreadable \(category.rawValue) item was skipped."
                        )
                    }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as POSIXError where error.code == .ENOENT {
                continue
            } catch {
                warnings.append(
                    "\(category.rawValue) could not be fully scanned."
                )
            }
        }

        return ScanResult(
            candidates: results,
            warnings: Array(Set(warnings)).sorted()
        )
    }
}

public enum RemovalPlanner {
    public static func make(
        candidates: [Candidate],
        selection: Set<String>
    ) -> [Candidate] {
        let approved = candidates.filter {
            selection.contains($0.id) &&
            $0.eligibility != .blocked
        }
        .sorted {
            $0.url.pathComponents.count < $1.url.pathComponents.count
        }

        var result: [Candidate] = []

        for candidate in approved {
            let overlaps = result.contains { parent in
                let components = parent.url.pathComponents
                return candidate.url.pathComponents
                    .starts(with: components)
            }

            if !overlaps {
                result.append(candidate)
            }
        }

        // Move the application last. This allows its identity to
        // remain available while reviewing associated files.
        return result.sorted {
            $0.category != .application &&
            $1.category == .application
        }
    }
}
