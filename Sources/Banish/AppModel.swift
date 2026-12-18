import Foundation
import SwiftUI
import AppKit
import BanishCore

enum Destination: String, CaseIterable, Identifiable {
    case apps = "Applications"
    case history = "History"
    case settings = "Settings"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .apps: return "square.grid.2x2.fill"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape.fill"
        }
    }
}

enum AppSort: String, CaseIterable {
    case size = "Size"
    case name = "Name"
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

    private let operations = OperationCoordinator()
    private var scanTask: Task<Void, Never>?
    private var inventoryTask: Task<Void, Never>?
    private var scanWorker: Task<ScanResult, Error>?
    private var generation = UUID()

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
