import SwiftUI
import BanishCore

struct LeftoversView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Files whose app is no longer on this Mac. Nothing is ticked for you.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Scan Again") { model.loadLeftovers() }
                    .disabled(model.scanningLeftovers || model.busy)
            }
            .padding(14)
            Divider()

            if model.scanningLeftovers || model.leftovers == nil {
                ProgressView("Looking for leftovers…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let result = model.leftovers, !result.candidates.isEmpty {
                let groups = Dictionary(grouping: result.candidates, by: \.bundleID)
                    .sorted { rank($0.value) > rank($1.value) }
                List {
                    ForEach(result.warnings, id: \.self) { Banner(text: $0) }
                    ForEach(groups, id: \.key) { id, items in
                        Section("\(id) · \(formattedBytes(items.compactMap(\.bytes).reduce(0, +)))") {
                            ForEach(items) {
                                CandidateRow(item: $0, selection: $model.leftoverIDs, title: $0.category.rawValue)
                            }
                        }
                    }
                }
                .listStyle(.inset)
                RemoveBar(plan: model.leftoverPlan)
            } else if let result = model.leftovers {
                EmptyState(
                    symbol: "checkmark.circle",
                    title: "No leftovers found",
                    text: (["No caches, logs, preferences or saved state from a missing app were found."] + result.warnings).joined(separator: " ")
                ) {}
            }
        }
    }

    /// Removable groups first, biggest first.
    private func rank(_ items: [Candidate]) -> (Int, Int64) {
        (items.contains { $0.eligibility == .manual } ? 1 : 0, items.compactMap(\.bytes).reduce(0, +))
    }
}

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.history.isEmpty {
            EmptyState(
                symbol: "clock.arrow.circlepath",
                title: "Nothing removed yet",
                text: "What you move to the Trash with Banish is listed here, so you can put it back."
            ) {
                Button("Show Apps") { model.tab = .apps }
            }
        } else {
            List(model.history) { entry in
                HistoryRow(entry: entry, expanded: entry.id == model.history.first?.id)
            }
            .listStyle(.inset)
        }
    }
}

struct HistoryRow: View {
    @EnvironmentObject private var model: AppModel
    let entry: HistoryEntry
    @StateObject private var open: LocalState<Bool>

    init(entry: HistoryEntry, expanded: Bool) {
        self.entry = entry
        _open = StateObject(wrappedValue: LocalState(expanded))
    }

    var body: some View {
        DisclosureGroup(isExpanded: $open.value) {
            ForEach(entry.items) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.shortPath(item.original))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                        Text(item.message).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if item.outcome == .moved {
                        Button("Put Back") { model.putBack(entry.id, item: item.id) }
                            .disabled(model.busy)
                            .accessibilityLabel("Put back \(item.original.lastPathComponent)")
                    }
                }
                .padding(.vertical, 2)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.appName).fontWeight(.medium)
                    Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(entry.movedCount) of \(entry.items.count) in Trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if entry.movedCount > 0 {
                    Button("Put Back All") { model.putBack(entry.id) }
                        .disabled(model.busy)
                        .accessibilityLabel("Put back everything from \(entry.appName)")
                }
            }
            .padding(.vertical, 4)
        }
    }
}
