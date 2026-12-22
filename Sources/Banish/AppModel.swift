import AppKit
import SwiftUI
import BanishCore

enum Tab: String, CaseIterable, Identifiable {
    case apps = "Apps"
    case leftovers = "Leftovers"
    case history = "History"
    var id: Self { self }
}

enum AppSort: String, CaseIterable, Identifiable {
    case size = "Size"
    case lastUsed = "Longest unused"
    case name = "Name"
    var id: Self { self }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var tab: Tab = .apps { didSet { if tab == .leftovers, leftovers == nil { loadLeftovers() } } }
    @Published var apps: [InstalledApp] = []
    @Published var search = ""
    @Published var sort: AppSort = .size
    @Published var loading = false
    @Published var inventoryWarnings: [String] = []

    @Published var selectedPath: String? { didSet { if oldValue != selectedPath { inspect() } } }
    @Published var scan: ScanResult?
    @Published var selectedIDs = Set<String>()

    /// nil until the first leftovers scan.
    @Published var leftovers: CleanupScanResult?
    @Published var leftoverIDs = Set<String>()
    @Published var scanningLeftovers = false

    @Published var history: [HistoryEntry] = []
    @Published var lastRemoval: HistoryEntry?
    @Published var busy = false
    @Published var running = Set<String>()
    @Published var confirming = false
    @Published var quitPrompt = false
    @Published var message: String?

    let policy: PathPolicy
    private let operations: OperationCoordinator
    private var scanTask: Task<Void, Never>?
    private var sizeTask: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?

    init(policy: PathPolicy = PathPolicy(), operations: OperationCoordinator? = nil) {
        self.policy = policy
        self.operations = operations ?? OperationCoordinator(policy: policy)
    }

    // MARK: - Derived

    var visibleApps: [InstalledApp] {
        apps.filter {
            !$0.protected &&
            (search.isEmpty ||
             $0.name.localizedCaseInsensitiveContains(search) ||
             $0.bundleID.localizedCaseInsensitiveContains(search))
        }
        .sorted { left, right in
            switch sort {
            case .size where left.bytes != right.bytes:
                return (left.bytes ?? -1) > (right.bytes ?? -1)
            case .lastUsed where left.lastUsed != right.lastUsed:
                return (left.lastUsed ?? .distantPast) < (right.lastUsed ?? .distantPast)
            default:
                return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
            }
        }
    }

    var selectedApp: InstalledApp? { apps.first { $0.url.path == selectedPath } }

    var plan: [Candidate] {
        RemovalPlanner.make(candidates: scan?.candidates ?? [], selection: selectedIDs)
    }

    var leftoverPlan: [Candidate] {
        RemovalPlanner.make(candidates: leftovers?.candidates ?? [], selection: leftoverIDs)
    }

    func isRunning(_ app: InstalledApp) -> Bool {
        !running.isDisjoint(with: app.helperIDs.union([app.bundleID]))
    }

    // MARK: - Loading

    func start() {
        updateRunning()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.updateRunning() }
            }
        }
        refresh()
        loadHistory()
    }

    private func updateRunning() {
        running = Set(NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }.compactMap(\.bundleIdentifier))
    }

    /// Lists apps at once, then fills in sizes a few at a time.
    func refresh() {
        guard !busy else { return }
        loading = true
        loadTask?.cancel()
        sizeTask?.cancel()
        let policy = policy

        loadTask = Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try AppDiscovery(policy: policy).load()
                }.value
                guard !Task.isCancelled else { return }
                let old = Dictionary(apps.map { ($0.url.path, $0.bytes) }, uniquingKeysWith: { a, _ in a })
                apps = result.apps.map {
                    var app = $0
                    app.bytes = old[app.url.path] ?? nil
                    return app
                }
                inventoryWarnings = result.warnings
                // Rescan the open app too, so "changed since the scan" has a way out.
                if selectedApp == nil { selectedPath = nil } else { inspect() }
                measureSizes()
            } catch {
                message = error.localizedDescription
            }
            loading = false
        }
    }

    private func measureSizes() {
        let urls = apps.filter { !$0.protected }.map(\.url)
        sizeTask = Task {
            await SizeCalculator.measureEach(urls) { index, size in
                await MainActor.run {
                    if !Task.isCancelled, let row = apps.firstIndex(where: { $0.url.path == urls[index].path }) {
                        apps[row].bytes = size
                    }
                }
            }
        }
    }

    // MARK: - One app

    func inspect() {
        scanTask?.cancel()
        scan = nil
        selectedIDs = []
        lastRemoval = selectedPath == nil ? lastRemoval : nil
        guard let app = selectedApp else { return }
        let policy = policy
        let inventory = apps

        scanTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                try await FootprintScanner(policy: policy).scan(app, inventory: inventory)
            }
            do {
                let result = try await withTaskCancellationHandler {
                    try await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled else { return }
                scan = result
                selectedIDs = Set(result.candidates.filter(\.preselected).map(\.id))
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    /// An app opened from the panel or dropped on the window.
    func open(_ url: URL) {
        let path = url.standardizedFileURL.path
        tab = .apps
        if let app = apps.first(where: { $0.url.standardizedFileURL.path == path }) {
            if app.protected {
                message = "\(app.name) is part of macOS or is Banish itself, so it can't be removed."
            } else {
                search = ""
                selectedPath = app.url.path
            }
        } else {
            message = "Banish removes apps that are in the Applications folder. Move “\(url.lastPathComponent)” there, then press ⌘R."
        }
    }

    func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = policy.applicationRoots.first
        panel.prompt = "Show Files"
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    // MARK: - Remove

    /// ⌘⌫. In a text field it is the text's own shortcut; the button must not be.
    func removeShortcut() {
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
            editor.deleteToBeginningOfLine(nil)
        } else {
            requestRemoval()
        }
    }

    func requestRemoval() {
        guard !busy else { return }
        if tab == .leftovers {
            if !leftoverPlan.isEmpty { confirming = true }
        } else if tab == .apps, let app = selectedApp, !plan.isEmpty {
            updateRunning()
            if isRunning(app) { quitPrompt = true } else { confirming = true }
        }
    }

    func quitSelected() {
        guard let app = selectedApp else { return }
        let ids = app.helperIDs.union([app.bundleID])
        for running in NSWorkspace.shared.runningApplications
        where ids.contains(running.bundleIdentifier ?? "") {
            running.terminate()
        }
        Task {
            for _ in 0..<30 {
                updateRunning()
                if !isRunning(app) {
                    confirming = true
                    return
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            message = "\(app.name) is still running. Quit it (it may live in the menu bar), then try again. Nothing was moved."
        }
    }

    func remove() {
        if tab == .leftovers {
            let plan = leftoverPlan
            perform {
                try await self.operations.executeCleanup(
                    title: "Leftovers", candidates: plan, selection: Set(plan.map(\.id)))
            }
        } else if let app = selectedApp, let scan {
            let selection = selectedIDs
            let ids = app.helperIDs.union([app.bundleID])
            perform {
                try await self.operations.execute(
                    app: app, candidates: scan.candidates, selection: selection,
                    isRunning: {
                        await MainActor.run {
                            NSWorkspace.shared.runningApplications.contains {
                                !$0.isTerminated && ids.contains($0.bundleIdentifier ?? "")
                            }
                        }
                    })
            }
        }
    }

    private func perform(_ work: @escaping () async throws -> HistoryEntry) {
        busy = true
        Task {
            var done: HistoryEntry?
            do {
                done = try await work()
            } catch {
                message = error.localizedDescription
            }
            busy = false
            if done != nil {
                if tab == .apps { selectedPath = nil }
                lastRemoval = done
                leftoverIDs = []
            }
            reload()
        }
    }

    private func reload() {
        loadHistory()
        refresh()
        if leftovers != nil { loadLeftovers() }
    }

    // MARK: - Put back

    func loadHistory() {
        Task {
            do {
                history = try await operations.history()
            } catch {
                message = "Banish could not read its history, so it will not move anything. \(error.localizedDescription)"
            }
        }
    }

    func putBack(_ entry: UUID, item: UUID? = nil) {
        guard !busy else { return }
        busy = true
        Task {
            do {
                if let item {
                    try await operations.putBack(entryID: entry, itemID: item)
                } else {
                    let failures = try await operations.putBackAll(entryID: entry)
                    if !failures.isEmpty { message = failures.joined(separator: "\n") }
                }
            } catch {
                message = error.localizedDescription
            }
            busy = false
            if lastRemoval?.id == entry { lastRemoval = nil }
            reload()
        }
    }

    /// ⌘Z: put back the most recent removal that still has items in the Trash.
    func undoLast() {
        // While typing, ⌘Z undoes text, never a removal.
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
            editor.undoManager?.undo()
            return
        }
        if let entry = history.first(where: { $0.movedCount > 0 }) { putBack(entry.id) }
    }

    // MARK: - Leftovers

    func loadLeftovers() {
        guard !scanningLeftovers else { return }
        scanningLeftovers = true
        leftoverIDs = []
        let pending = loadTask
        let policy = policy

        Task {
            await pending?.value

            // An unreadable history must not look like an empty one.
            let records = (try? await operations.history()) ?? []
            var removed: [String: String] = [:]
            for entry in records {
                for item in entry.items
                where (item.source ?? .uninstaller) == .uninstaller && item.outcome == .moved {
                    removed[item.bundleID] = removed[item.bundleID] ?? entry.appName
                }
            }
            let installed = Set(apps.flatMap { [$0.bundleID] + $0.helperIDs })
            let complete = inventoryWarnings.isEmpty && !apps.isEmpty

            leftovers = await Task.detached(priority: .userInitiated) {
                await OrphanScanner(policy: policy) { id in
                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                        .map { !$0.path.contains("/.Trash/") } ?? false
                }
                .scan(installedBundleIDs: installed, frozenBundleIDs: removed, inventoryComplete: complete)
            }.value
            scanningLeftovers = false
        }
    }

    func openFullDiskAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func shortPath(_ url: URL) -> String {
        url.path.hasPrefix(policy.home.path + "/")
            ? "~" + url.path.dropFirst(policy.home.path.count)
            : url.path
    }
}
