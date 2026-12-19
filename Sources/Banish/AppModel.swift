import Foundation
import SwiftUI
import AppKit
import BanishCore

enum Destination: String, CaseIterable, Identifiable {
    case apps = "Applications"
    case storage = "Storage"
    case junk = "Junk Cleanup"
    case orphans = "Possible Leftovers"
    case history = "History"
    case settings = "Settings"

    var id: Self { self }

    /// Short sidebar label for destinations whose full name does not fit.
    var label: String {
        switch self {
        case .orphans: return "Leftovers"
        default: return rawValue
        }
    }

    /// Lower-case key used by the `BANISH_START_TAB` QA hook.
    var key: String {
        switch self {
        case .apps: return "apps"
        case .storage: return "storage"
        case .junk: return "junk"
        case .orphans: return "orphans"
        case .history: return "history"
        case .settings: return "settings"
        }
    }

    var symbol: String {
        switch self {
        case .apps: return "square.grid.2x2.fill"
        case .storage: return "internaldrive.fill"
        case .junk: return "wand.and.stars"
        case .orphans: return "questionmark.folder.fill"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape.fill"
        }
    }
}

enum AppSort: String, CaseIterable {
    case size = "Size"
    case name = "Name"
}

struct CleanupRequest: Identifiable {
    let id = UUID()
    let title: String
    let candidates: [Candidate]
}

@MainActor
final class AppModel: ObservableObject {
    @Published var destination: Destination = .apps
    @Published var apps: [InstalledApp] = []
    @Published var selectedApp: InstalledApp?
    @Published var candidates: [Candidate] = []
    @Published var selectedIDs = Set<String>()
    @Published var history: [HistoryEntry] = []
    @Published var warnings: [String] = []
    @Published var inventoryWarnings: [String] = []

    @Published var search = ""
    @Published var sort: AppSort = .size
    @Published var scanning = false
    @Published var loading = false
    @Published var executing = false
    @Published var confirmation = false
    @Published var quitPrompt = false
    @Published var errorMessage: String?
    @Published var report: HistoryEntry?

    // Storage
    @Published var storagePath: URL?
    @Published var storageListing: StorageListing?
    @Published var storageSelectedID: String?
    @Published var storageLoading = false
    @Published var storageMessage: String?

    // Junk Cleanup
    @Published var junkCandidates: [Candidate] = []
    @Published var junkSelectedIDs = Set<String>()
    @Published var junkWarnings: [String] = []
    @Published var junkNotes: [String] = []
    @Published var junkLoading = false
    @Published var junkLoaded = false

    // Possible Leftovers
    @Published var orphanCandidates: [Candidate] = []
    @Published var orphanWarnings: [String] = []
    @Published var orphanNotes: [String] = []
    @Published var orphanLoading = false
    @Published var orphanLoaded = false

    @Published var cleanupRequest: CleanupRequest?

    private let operations = OperationCoordinator()
    private var scanTask: Task<Void, Never>?

    // shortcut: env hook so screenshots can open a specific tab without
    // clicking; drop it once UI tests exist.
    init() {
        let env = ProcessInfo.processInfo.environment
        if let key = env["BANISH_START_TAB"] {
            destination = Destination.allCases.first { $0.key == key } ?? .apps
        }
    }
    private var inventoryTask: Task<Void, Never>?
    private var scanWorker: Task<ScanResult, Error>?
    private var generation = UUID()
    private var storageGeneration = UUID()
    private var storageTask: Task<Void, Never>?

    var visibleApps: [InstalledApp] {
        let filtered = apps.filter {
            search.isEmpty ||
            $0.name.localizedCaseInsensitiveContains(search) ||
            $0.bundleID.localizedCaseInsensitiveContains(search)
        }

        return filtered.sorted { left, right in
            if sort == .size && left.bytes != right.bytes {
                return (left.bytes ?? -1) > (right.bytes ?? -1)
            }

            return left.name.localizedCaseInsensitiveCompare(
                right.name
            ) == .orderedAscending
        }
    }

    var plan: [Candidate] {
        RemovalPlanner.make(
            candidates: candidates,
            selection: selectedIDs
        )
    }

    var selectedBytes: Int64 {
        plan.compactMap(\.bytes).reduce(0, +)
    }

    var footprintBytes: Int64 {
        candidates.filter { $0.eligibility != .blocked }
            .compactMap(\.bytes)
            .reduce(0, +)
    }

    func start() {
        refresh()
        loadHistory()
    }

    func refresh() {
        guard !loading, !executing else { return }

        loading = true

        inventoryTask = Task {
            do {
                let result = try await Task.detached(
                    priority: .userInitiated
                ) {
                    try AppDiscovery().load()
                }.value

                apps = result.apps
                inventoryWarnings = result.warnings
            } catch {
                errorMessage = error.localizedDescription
            }

            loading = false
        }
    }

    func inspect(_ app: InstalledApp) {
        guard !app.protected, !executing else { return }

        cancelScan()

        selectedApp = app
        candidates = []
        warnings = []
        selectedIDs = []
        scanning = true

        let token = UUID()
        generation = token

        let inventory = apps

        let worker = Task.detached(
            priority: .userInitiated
        ) {
            try FootprintScanner().scan(
                app,
                inventory: inventory
            )
        }

        scanWorker = worker

        scanTask = Task {
            do {
                let result = try await worker.value

                guard generation == token,
                      !Task.isCancelled else { return }

                candidates = result.candidates
                warnings = result.warnings

                selectedIDs = Set(
                    result.candidates.filter(\.preselected).map(\.id)
                )
            } catch is CancellationError {
                // Deliberate cancellation.
            } catch {
                guard generation == token else { return }
                errorMessage = error.localizedDescription
            }

            if generation == token {
                scanning = false
            }
        }
    }

    func cancelScan() {
        generation = UUID()
        scanTask?.cancel()
        scanWorker?.cancel()
        scanTask = nil
        scanWorker = nil
        scanning = false
    }

    func back() {
        guard !executing else { return }

        cancelScan()
        selectedApp = nil
        candidates = []
        selectedIDs = []
        warnings = []
    }

    func loadHistory() {
        Task {
            do {
                history = try await operations.history()
            } catch {
                errorMessage =
                    "Banish could not read its history. " +
                    error.localizedDescription
            }
        }
    }

    func isRunning(_ app: InstalledApp) -> Bool {
        let ids = app.helperIDs.union([app.bundleID])

        return NSWorkspace.shared.runningApplications.contains {
            guard let id = $0.bundleIdentifier else { return false }
            return ids.contains(id) && !$0.isTerminated
        }
    }

    func reviewRemoval() {
        guard let selectedApp,
              !plan.isEmpty,
              !executing else { return }

        if isRunning(selectedApp) {
            quitPrompt = true
        } else {
            confirmation = true
        }
    }

    func requestQuit() {
        guard let selectedApp else { return }

        Task {
            let running = NSWorkspace.shared.runningApplications
                .filter {
                    $0.bundleIdentifier == selectedApp.bundleID &&
                    $0.bundleURL?.standardizedFileURL.path ==
                        selectedApp.url.standardizedFileURL.path
                }

            for application in running {
                application.terminate()
            }

            for _ in 0..<30 {
                if !isRunning(selectedApp) {
                    confirmation = true
                    return
                }

                try? await Task.sleep(nanoseconds: 250_000_000)
            }

            errorMessage =
                "The application or one of its helpers is still running. " +
                "Quit it normally, then try again. Nothing was moved."
        }
    }

    func execute() {
        guard let app = selectedApp,
              !executing,
              !plan.isEmpty else { return }

        confirmation = false
        executing = true

        let approved = selectedIDs
        let reviewed = candidates
        let identifiers = app.helperIDs.union([app.bundleID])

        Task {
            do {
                let result = try await operations.execute(
                    app: app,
                    candidates: reviewed,
                    selection: approved,
                    isRunning: {
                        await MainActor.run {
                            NSWorkspace.shared.runningApplications
                                .contains { running in
                                    guard let id =
                                        running.bundleIdentifier else {
                                        return false
                                    }

                                    return identifiers.contains(id) &&
                                        !running.isTerminated
                                }
                        }
                    }
                )

                report = result
            } catch {
                errorMessage =
                    "The operation stopped. Check History before trying again. " +
                    error.localizedDescription
            }

            executing = false
            back()
            loadHistory()
            refresh()
        }
    }

    func putBack(_ entry: HistoryEntry, item: HistoryItem) {
        guard !executing else { return }

        executing = true

        Task {
            do {
                try await operations.putBack(
                    entryID: entry.id,
                    itemID: item.id
                )
            } catch {
                errorMessage = error.localizedDescription
            }

            executing = false
            loadHistory()
            refresh()
        }
    }

    // MARK: - Storage

    func startStorageIfNeeded() {
        guard storagePath == nil else { return }

        // Caches is the most useful first stop and far cheaper to measure
        // than the whole home folder.
        let caches = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches")

        if FileManager.default.fileExists(atPath: caches.path) {
            loadStorage(caches)
        } else {
            loadStorage(FileManager.default.homeDirectoryForCurrentUser)
        }
    }

    func loadStorage(_ url: URL) {
        guard !executing else { return }

        storageTask?.cancel()

        let target = url
        storagePath = target
        storageSelectedID = nil
        storageMessage = nil
        storageLoading = true

        let token = UUID()
        storageGeneration = token

        storageTask = Task {
            do {
                let listing = try await StorageScanner().list(target)

                guard storageGeneration == token else { return }
                storageListing = listing
            } catch is CancellationError {
                return
            } catch {
                guard storageGeneration == token else { return }
                storageListing = nil
                storageMessage = error.localizedDescription
            }

            if storageGeneration == token {
                storageLoading = false
            }
        }
    }

    func storageUp() {
        guard let path = storagePath else { return }
        let parent = path.deletingLastPathComponent()
        guard parent.path != path.path else { return }
        loadStorage(parent)
    }

    func chooseStorageFolder() {
        guard !executing else { return }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Open"
        panel.message = "Choose a folder to inspect. Only approved cleanup folders can be moved to Trash."
        panel.directoryURL = storagePath ??
            FileManager.default.homeDirectoryForCurrentUser

        if panel.runModal() == .OK, let url = panel.url {
            loadStorage(url)
        }
    }

    var storageSelection: StorageEntry? {
        guard let id = storageSelectedID else { return nil }
        return storageListing?.entries.first { $0.id == id }
    }

    func requestStorageTrash() {
        guard let entry = storageSelection,
              let candidate = entry.candidate,
              !executing else { return }

        cleanupRequest = CleanupRequest(
            title: "Storage: \(entry.name)",
            candidates: [candidate]
        )
    }

    // MARK: - Junk Cleanup

    func startJunkIfNeeded() {
        guard !junkLoaded, !junkLoading else { return }
        loadJunk()
    }

    func loadJunk() {
        guard !junkLoading, !executing else { return }

        junkLoading = true
        junkSelectedIDs = []

        let inventory = inventoryTask

        Task {
            await inventory?.value

            let installed = Set(
                apps.flatMap { app in
                    Array(app.helperIDs) + [app.bundleID]
                }
            )
            let running = Set(
                NSWorkspace.shared.runningApplications
                    .filter { !$0.isTerminated }
                    .compactMap(\.bundleIdentifier)
            )

            let result = await Task.detached(
                priority: .userInitiated
            ) {
                await JunkScanner().scan(
                    installedBundleIDs: installed,
                    runningBundleIDs: running
                )
            }.value

            junkCandidates = result.candidates
            junkWarnings = result.warnings
            junkNotes = result.notes
            junkLoading = false
            junkLoaded = true
        }
    }

    var junkSelection: [Candidate] {
        junkCandidates.filter {
            junkSelectedIDs.contains($0.id) && $0.eligibility == .manual
        }
    }

    var junkSelectedBytes: Int64 {
        junkSelection.compactMap(\.bytes).reduce(0, +)
    }

    func requestJunkCleanup() {
        let picked = junkSelection
        guard !picked.isEmpty, !executing else { return }

        cleanupRequest = CleanupRequest(
            title: "Junk Cleanup",
            candidates: picked
        )
    }

    // MARK: - Possible Leftovers

    func startOrphansIfNeeded() {
        guard !orphanLoaded, !orphanLoading else { return }
        loadOrphans()
    }

    func loadOrphans() {
        guard !orphanLoading, !executing else { return }

        orphanLoading = true

        let inventory = inventoryTask

        Task {
            await inventory?.value

            let records = (try? await operations.history()) ?? history
            var frozen: [String: String] = [:]

            for entry in records {
                for item in entry.items {
                    guard (item.source ?? .uninstaller) == .uninstaller,
                          item.outcome == .moved ||
                          item.outcome == .restored,
                          !item.bundleID.isEmpty,
                          frozen[item.bundleID] == nil else {
                        continue
                    }

                    frozen[item.bundleID] = entry.appName
                }
            }

            var installed = Set<String>()

            for app in apps {
                installed.insert(app.bundleID)
                installed.formUnion(app.helperIDs)
            }

            let complete = inventoryWarnings.isEmpty && !apps.isEmpty

            let result = await Task.detached(
                priority: .userInitiated
            ) {
                await OrphanScanner().scan(
                    installedBundleIDs: installed,
                    frozenBundleIDs: frozen,
                    inventoryComplete: complete
                )
            }.value

            orphanCandidates = result.candidates
            orphanWarnings = result.warnings
            orphanNotes = result.notes
            orphanLoading = false
            orphanLoaded = true
        }
    }

    func requestOrphanTrash(_ candidate: Candidate) {
        guard candidate.eligibility == .manual, !executing else { return }

        cleanupRequest = CleanupRequest(
            title: "Possible Leftover: \(candidate.url.lastPathComponent)",
            candidates: [candidate]
        )
    }

    // MARK: - Cleanup execution

    func executeCleanup(_ request: CleanupRequest) {
        guard !executing, !request.candidates.isEmpty else { return }

        cleanupRequest = nil
        executing = true

        let selection = Set(request.candidates.map(\.id))

        Task {
            do {
                let result = try await operations.executeCleanup(
                    title: request.title,
                    candidates: request.candidates,
                    selection: selection
                )

                report = result
            } catch {
                errorMessage =
                    "The operation stopped. Check History before trying again. " +
                    error.localizedDescription
            }

            executing = false
            loadHistory()

            switch destination {
            case .junk:
                loadJunk()
            case .orphans:
                loadOrphans()
            case .storage:
                if let path = storagePath {
                    loadStorage(path)
                }
            default:
                break
            }
        }
    }

    func openPermissions() {
        let address =
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"

        if let url = URL(string: address) {
            NSWorkspace.shared.open(url)
        }
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
