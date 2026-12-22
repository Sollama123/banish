import Foundation

public struct CleanupScanResult: Sendable {
    public let candidates: [Candidate]
    public let warnings: [String]
}

/// Files in `~/Library` whose identifier matches no app on this Mac. Never preselected.
public struct OrphanScanner: Sendable {
    public let policy: PathPolicy
    private let isKnownApp: @Sendable (String) -> Bool

    /// `isKnownApp` catches apps installed outside the Applications folders
    /// (the app passes a Launch Services lookup).
    public init(
        policy: PathPolicy = PathPolicy(),
        isKnownApp: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.policy = policy
        self.isKnownApp = isKnownApp
    }

    public func scan(
        installedBundleIDs: Set<String>,
        frozenBundleIDs: [String: String],
        inventoryComplete: Bool
    ) async -> CleanupScanResult {
        let installed = Set(installedBundleIDs.map { $0.lowercased() })
        let vendors = Set(installed.map { PathPolicy.vendor(of: $0) })
        var removed: [String: String] = [:]
        for (key, value) in frozenBundleIDs { removed[key.lowercased()] = value }

        struct Picked {
            let url: URL
            let category: Category
            let token: String
            let confidence: Confidence
            let eligibility: Eligibility
            let reason: String
            let identity: FileIdentity
            let root: FileIdentity
        }

        var picked: [Picked] = []
        var warnings = Set<String>()
        var seen = Set<String>()

        // Containers and group containers are left out: their names prove too little.
        for (category, folder) in policy.roots
        where ![.containers, .groups, .launchAgents].contains(category) {
            guard let root = try? FileSafety.identity(folder), root.directory else { continue }

            let urls: [URL]
            do {
                urls = try FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
                )
            } catch {
                warnings.insert("\(category.rawValue) could not be read.")
                continue
            }

            for url in urls {
                var token = url.lastPathComponent
                guard !PathPolicy.isProtectedName(token) else { continue }

                if category == .preferences {
                    guard token.hasSuffix(".plist") else { continue }
                    token = String(token.dropLast(6))
                    if folder.lastPathComponent == "ByHost" {
                        var parts = token.split(separator: ".")
                        if parts.count > 1, parts.last!.count >= 8,
                           parts.last!.allSatisfy({ $0.isHexDigit || $0 == "-" }) {
                            parts.removeLast()
                        }
                        token = parts.joined(separator: ".")
                    }
                } else if category == .savedState {
                    guard token.hasSuffix(".savedState") else { continue }
                    token = String(token.dropLast(11))
                } else if category == .web, token.hasSuffix(".binarycookies") {
                    token = String(token.dropLast(14))
                }

                let lower = token.lowercased()
                guard PathPolicy.isIdentifierShaped(token),
                      // Installed, or a helper of something installed.
                      !installed.contains(where: { lower == $0 || lower.hasPrefix($0 + ".") }),
                      !isKnownApp(token),
                      seen.insert(url.path).inserted,
                      let identity = try? FileSafety.identity(url),
                      identity.device == root.device else { continue }

                let history = removed[lower] ??
                    removed.first(where: { lower.hasPrefix($0.key + ".") })?.value
                let confidence: Confidence
                var eligibility = Eligibility.manual
                let reason: String

                if let app = history {
                    confidence = .high
                    reason = "Left behind by \(app), which you removed with Banish."
                } else if category != .support, lower.split(separator: ".").count >= 3 {
                    confidence = .review
                    if vendors.contains(PathPolicy.vendor(of: token)) {
                        eligibility = .blocked
                        reason = "You still have an app from this developer that may use it, so it stays."
                    } else {
                        reason = "No installed app has this identifier. It could belong to a command-line tool or service: check first."
                    }
                } else {
                    continue
                }

                picked.append(Picked(
                    url: url, category: category, token: token,
                    confidence: confidence,
                    eligibility: inventoryComplete ? eligibility : .blocked,
                    reason: inventoryComplete ? reason :
                        "Not every Applications folder could be read, so nothing can be removed here.",
                    identity: identity, root: root
                ))
            }
        }

        let sizes = await SizeCalculator.measureAll(picked.map(\.url))

        let candidates = zip(picked, sizes).map { item, size in
            Candidate(
                url: item.url,
                category: item.category,
                confidence: item.confidence,
                eligibility: item.eligibility,
                reason: item.reason,
                bytes: size,
                identity: item.identity,
                rootIdentity: item.root,
                bundleID: item.token,
                appURL: item.url,
                source: .orphan
            )
        }

        return CleanupScanResult(candidates: candidates, warnings: warnings.sorted())
    }
}
