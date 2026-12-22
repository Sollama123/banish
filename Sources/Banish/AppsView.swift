import SwiftUI
import BanishCore

struct AppsView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 300)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Button("Find") { searching = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var sidebar: some View {
        let apps = model.visibleApps
        return VStack(spacing: 8) {
            TextField("Search apps (⌘F)", text: $model.search)
                .textFieldStyle(.roundedBorder)
                .focused($searching)
            Picker("Sort by", selection: $model.sort) {
                ForEach(AppSort.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu)

            List(apps, selection: $model.selectedPath) { app in
                AppRow(app: app).tag(app.url.path)
            }
            .listStyle(.inset)
            .overlay {
                if apps.isEmpty {
                    if model.loading {
                        ProgressView("Looking for apps…")
                    } else {
                        Text(model.search.isEmpty ? "No removable apps found." : "No app matches “\(model.search)”.")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Text("\(apps.count) apps. macOS’s own apps are hidden.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
    }

    @ViewBuilder private var detail: some View {
        if let app = model.selectedApp {
            AppDetail(app: app)
        } else if let done = model.lastRemoval {
            RemovalResult(entry: done)
        } else {
            EmptyState(
                symbol: "arrow.down.app",
                title: "Which app should go?",
                text: "Pick one on the left or drop it here. You see every file Banish found before anything moves."
            ) {
                Button("Open App… (⌘O)") { model.chooseApp() }
            }
        }
    }
}

struct AppRow: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    private var used: String {
        if model.isRunning(app) { return "Running" }
        guard let date = app.lastUsed else { return "Version \(app.version)" }
        return "Used " + date.formatted(.relative(presentation: .named))
    }

    var body: some View {
        HStack(spacing: 10) {
            FileIcon(url: app.url)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).lineLimit(1)
                Text(used).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(app.bytes.map { formattedBytes($0) } ?? "…")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct AppDetail: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let scan = model.scan {
                List {
                    ForEach(scan.warnings, id: \.self) { warning in
                        HStack {
                            Banner(text: warning + " Some files may be missing from this list.")
                            Button("Full Disk Access…") { model.openFullDiskAccess() }
                        }
                    }
                    ForEach(scan.notes, id: \.self) { Banner(text: $0, symbol: "info.circle") }
                    ForEach(scan.candidates.sorted { order($0) < order($1) }) { item in
                        CandidateRow(item: item, selection: $model.selectedIDs, title: item.category.rawValue)
                    }
                    if scan.candidates.count == 1 {
                        Text("No other files were found in your Library.")
                            .foregroundStyle(.secondary)
                    }
                }
                .listStyle(.inset)
                RemoveBar(plan: model.plan)
            } else {
                ProgressView("Finding \(app.name)’s files…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// The app, then what is ticked by default, then the rest, then what stays.
    private func order(_ item: Candidate) -> Int {
        if item.category == .application { return 0 }
        if item.preselected { return 1 }
        return item.eligibility == .blocked ? 3 : 2
    }

    private var header: some View {
        HStack(spacing: 14) {
            FileIcon(url: app.url, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.title2.weight(.semibold)).lineLimit(1)
                Text("Version \(app.version) · \(app.bundleID)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)
            }
            Spacer()
            if let scan = model.scan {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(formattedBytes(scan.candidates.compactMap(\.bytes).reduce(0, +)))
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                    Menu("Select") {
                        Button("Only certain files") {
                            model.selectedIDs = Set(scan.candidates.filter(\.preselected).map(\.id))
                        }
                        Button("Everything that can be removed") {
                            model.selectedIDs = Set(scan.candidates.filter { $0.eligibility != .blocked }.map(\.id))
                        }
                        Button("Nothing") { model.selectedIDs = [] }
                    }
                    .fixedSize()
                }
            }
        }
        .padding(16)
    }
}

/// What just happened, with undo right there.
struct RemovalResult: View {
    @EnvironmentObject private var model: AppModel
    let entry: HistoryEntry

    var body: some View {
        let stayed = entry.items.filter { $0.outcome != .moved }
        VStack(spacing: 0) {
            EmptyState(
                symbol: stayed.isEmpty ? "checkmark.circle" : "exclamationmark.circle",
                title: stayed.isEmpty ? "\(entry.appName) is in the Trash" : "\(entry.movedCount) of \(entry.items.count) items moved",
                text: "\(formattedBytes(entry.movedBytes)) moved. The space is freed when you empty the Trash; until then you can undo."
            ) {
                HStack {
                    Button("Put Back (⌘Z)") { model.putBack(entry.id) }
                        .disabled(entry.movedCount == 0 || model.busy)
                    Button("Done") { model.lastRemoval = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            if !stayed.isEmpty {
                List(stayed) { item in
                    VStack(alignment: .leading) {
                        Text(model.shortPath(item.original)).font(.caption.monospaced())
                        Text(item.message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .listStyle(.inset)
                .frame(maxHeight: 200)
            }
        }
    }
}
