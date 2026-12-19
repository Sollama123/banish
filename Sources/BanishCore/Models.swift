import Foundation

public enum Category: String, Codable, CaseIterable, Sendable {
    case application = "Application"
    case cache = "Caches"
    case preferences = "Preferences"
    case logs = "Logs"
    case support = "Application Support"
    case containers = "Containers"
    case groups = "Group Containers"
    case savedState = "Saved Application State"
    case web = "Web Storage"
    case launchAgents = "Launch Agents"

    public var symbol: String {
        switch self {
        case .application: return "app.fill"
        case .cache: return "internaldrive.fill"
        case .preferences: return "slider.horizontal.3"
        case .logs: return "doc.text.fill"
        case .support: return "folder.fill"
        case .containers: return "shippingbox.fill"
        case .groups: return "square.stack.3d.up.fill"
        case .savedState: return "clock.fill"
        case .web: return "globe"
        case .launchAgents: return "bolt.fill"
        }
    }
}

public enum ScanSource: String, Codable, Sendable {
    case uninstaller
    case storage
    case junk
    case orphan
}

public enum Confidence: String, Codable, Sendable {
    case high = "High"
    case likely = "Likely"
    case review = "Review"
}

public enum Eligibility: String, Codable, Sendable {
    case standard
    case manual
    case blocked
}

public struct FileIdentity: Codable, Equatable, Sendable {
    public let device: UInt64
    public let inode: UInt64
    public let birthSeconds: Int64
    public let birthNanos: Int64
    public let modifiedSeconds: Int64
    public let modifiedNanos: Int64
    public let directory: Bool

    public func sameObject(as other: FileIdentity) -> Bool {
        device == other.device &&
        inode == other.inode &&
        birthSeconds == other.birthSeconds &&
        birthNanos == other.birthNanos &&
        directory == other.directory
    }
}

public struct InstalledApp: Identifiable, Sendable {
    public var id: String { url.path }

    public let name: String
    public let bundleID: String
    public let version: String
    public let url: URL
    public let bytes: Int64?
    public let protected: Bool
    public let identity: FileIdentity
    public let helperIDs: Set<String>
}

public struct Candidate: Identifiable, Sendable {
    public var id: String { url.path }

    public let url: URL
    public let category: Category
    public let confidence: Confidence
    public let eligibility: Eligibility
    public let reason: String
    public let bytes: Int64?
    public let identity: FileIdentity
    public let rootIdentity: FileIdentity
    public let bundleID: String
    public let appURL: URL
    public let source: ScanSource

    public init(
        url: URL,
        category: Category,
        confidence: Confidence,
        eligibility: Eligibility,
        reason: String,
        bytes: Int64?,
        identity: FileIdentity,
        rootIdentity: FileIdentity,
        bundleID: String,
        appURL: URL,
        source: ScanSource = .uninstaller
    ) {
        self.url = url
        self.category = category
        self.confidence = confidence
        self.eligibility = eligibility
        self.reason = reason
        self.bytes = bytes
        self.identity = identity
        self.rootIdentity = rootIdentity
        self.bundleID = bundleID
        self.appURL = appURL
        self.source = source
    }

    public var preselected: Bool {
        confidence == .high && eligibility == .standard
    }
}

public struct ScanResult: Sendable {
    public let candidates: [Candidate]
    public let warnings: [String]

    public init(
        candidates: [Candidate],
        warnings: [String]
    ) {
        self.candidates = candidates
        self.warnings = warnings
    }
}

public struct InventoryResult: Sendable {
    public let apps: [InstalledApp]
    public let warnings: [String]
}

public enum ItemOutcome: String, Codable, Sendable {
    case pending
    case moved
    case failed
    case deferred
    case restoring
    case restored
    case unresolved
}

public struct HistoryItem: Codable, Identifiable, Sendable {
    public let id: UUID
    public let original: URL
    public var trashed: URL?
    public let category: Category
    public let bytes: Int64?
    public let identity: FileIdentity
    public let rootIdentity: FileIdentity
    public let bundleID: String
    public var outcome: ItemOutcome
    public var message: String
    /// nil means a legacy record from before sources existed -> treat as uninstaller.
    public var source: ScanSource?

    init(candidate: Candidate) {
        id = UUID()
        original = candidate.url
        trashed = nil
        category = candidate.category
        bytes = candidate.bytes
        identity = candidate.identity
        rootIdentity = candidate.rootIdentity
        bundleID = candidate.bundleID
        outcome = .pending
        message = "Awaiting move"
        source = candidate.source
    }
}

public struct HistoryEntry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let appName: String
    public let date: Date
    public var items: [HistoryItem]

    public var movedCount: Int {
        items.filter { $0.outcome == .moved }.count
    }

    public var movedBytes: Int64 {
        items.filter { $0.outcome == .moved }
            .compactMap(\.bytes)
            .reduce(0, +)
    }
}

public enum BanishError: LocalizedError {
    case unsafe(String)
    case changed
    case occupied
    case missing
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .unsafe(let reason):
            return reason
        case .changed:
            return "This item changed after scanning. Scan again."
        case .occupied:
            return "The original location is occupied. Nothing was overwritten."
        case .missing:
            return "The recorded Trash item is missing or has changed."
        case .unavailable(let reason):
            return reason
        }
    }
}

public func formattedBytes(_ value: Int64?) -> String {
    guard let value else { return "Unknown" }

    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.includesUnit = true
    formatter.isAdaptive = true

    return formatter.string(fromByteCount: value)
}
