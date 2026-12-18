import SwiftUI
import BanishCore

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeading(
                title: "History",
                subtitle: "See what moved and put individual items back."
            )

            if model.history.isEmpty {
                VStack(spacing: 17) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 43, weight: .light))
                        .foregroundStyle(Brand.lavender)
                        .frame(width: 95, height: 95)
                        .background(
                            Circle()
                                .fill(Brand.violet.opacity(0.12))
                        )

                    Text("Nothing here yet")
                        .font(.system(
                            size: 22,
                            weight: .semibold,
                            design: .rounded
                        ))

                    Text(
                        "Your uninstall history will appear here. It stays on this Mac."
                    )
                    .foregroundStyle(.secondary)

                    Button("Browse Applications") {
                        model.destination = .apps
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 15) {
                        ForEach(model.history) { entry in
                            HistoryCard(entry: entry)
                        }
                    }
                    .padding(1)
                }

                Text(
                    "Restoration requires the original Trash item and an available, vacant destination."
                )
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
        }
        .padding(28)
        .onAppear {
            model.loadHistory()
        }
    }
}

struct HistoryCard: View {
    @EnvironmentObject private var model: AppModel

    let entry: HistoryEntry
    @StateObject private var expanded = LocalState(true)

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Button {
                expanded.value.toggle()
            } label: {
                HStack(spacing: 13) {
                    Image(systemName: "archivebox.fill")
                        .foregroundStyle(Brand.lavender)
                        .font(.system(size: 19))
                        .frame(width: 42, height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Brand.violet.opacity(0.13))
                        )

                    VStack(alignment: .leading, spacing: 5) {
                        Text(entry.appName)
                            .font(.system(
                                size: 16,
                                weight: .semibold
                            ))

                        Text(
                            entry.date.formatted(
                                date: .abbreviated,
                                time: .shortened
                            )
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text("\(entry.movedCount) in Trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    Image(systemName: expanded.value
                          ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded.value {
                Divider()

                ForEach(entry.items) { item in
                    HStack(alignment: .top, spacing: 13) {
                        Image(systemName: item.category.symbol)
                            .foregroundStyle(.secondary)
                            .frame(width: 23)

                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.original.lastPathComponent)
                                .font(.system(
                                    size: 13,
                                    weight: .medium
                                ))

                            Text(abbreviated(item.original))
                                .font(.system(
                                    size: 11,
                                    design: .monospaced
                                ))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(
                                    horizontal: false,
                                    vertical: true
                                )

                            Text(item.message)
                                .font(.system(size: 11))
                                .foregroundStyle(
                                    item.outcome == .restored ||
                                    item.outcome == .moved
                                        ? Brand.mint : Brand.amber
                                )
                        }

                        Spacer()

                        if item.outcome == .moved {
                            Button {
                                model.putBack(entry, item: item)
                            } label: {
                                Label(
                                    "Put Back",
                                    systemImage: "arrow.uturn.backward"
                                )
                            }
                            .buttonStyle(.bordered)
                            .disabled(model.executing)
                        } else {
                            Tag(
                                text: item.outcome.rawValue.capitalized,
                                color: item.outcome == .restored
                                    ? Brand.mint : Brand.amber
                            )
                        }
                    }
                    .padding(.vertical, 5)
                }
            }
        }
        .padding(19)
        .surface()
    }
}

struct AccessSettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                PageHeading(
                    title: "Settings",
                    subtitle: "Your Mac. Your files. Your decisions."
                )

                HStack(spacing: 17) {
                    BanishMark(size: 60)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Banish")
                            .font(.system(
                                size: 23,
                                weight: .bold,
                                design: .rounded
                            ))

                        Text("Version 0.1.0 · Pre-alpha")
                            .foregroundStyle(.secondary)

                        Text("Free and open source")
                            .font(.system(size: 11))
                            .foregroundStyle(Brand.lavender)
                    }

                    Spacer()
                }
                .padding(20)
                .surface()

                VStack(alignment: .leading, spacing: 17) {
                    Label(
                        "Scan coverage",
                        systemImage: "lock.shield.fill"
                    )
                    .font(.system(size: 17, weight: .semibold))

                    Text(
                        "Banish works without Full Disk Access. macOS may restrict some application data, which can make scan results incomplete."
                    )
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                    Text(
                        "Banish reports access failures encountered during scanning rather than claiming to know the global permission state."
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 12) {
                        Button("Open Full Disk Access") {
                            model.openPermissions()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Brand.violet)

                        Button("Reveal Banish") {
                            model.reveal(Bundle.main.bundleURL)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(20)
                .surface()

                VStack(alignment: .leading, spacing: 19) {
                    Text("Built around your privacy")
                        .font(.system(size: 17, weight: .semibold))

                    privacyRow(
                        "network.slash",
                        "No telemetry",
                        "Banish does not transmit your scan results."
                    )

                    privacyRow(
                        "externaldrive.fill",
                        "Local history",
                        "Operation records remain in your Application Support folder."
                    )

                    privacyRow(
                        "trash.fill",
                        "Trash only",
                        "No permanent deletion or automatic Trash emptying."
                    )

                    privacyRow(
                        "person.crop.circle.badge.checkmark",
                        "No administrator privileges",
                        "Banish runs as your ordinary user account."
                    )
                }
                .padding(20)
                .surface()

                Text(
                    "History: ~/Library/Application Support/Banish/history.json"
                )
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            .padding(28)
        }
    }

    private func privacyRow(
        _ symbol: String,
        _ title: String,
        _ detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(Brand.mint)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))

                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ReportView: View {
    @EnvironmentObject private var model: AppModel

    let report: HistoryEntry

    var body: some View {
        VStack(spacing: 20) {
            let complete = report.movedCount == report.items.count

            Image(systemName: complete
                ? "checkmark.circle.fill"
                : "exclamationmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(complete ? Brand.mint : Brand.amber)

            Text(complete ? "Moved to Trash" : "Operation finished")
                .font(.system(
                    size: 25,
                    weight: .bold,
                    design: .rounded
                ))

            Text(
                "\(report.movedCount) of \(report.items.count) items moved · ≈ \(formattedBytes(report.movedBytes)) known size"
            )
            .foregroundStyle(.secondary)

            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(report.items) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.original.lastPathComponent)
                                .fontWeight(.medium)

                            Text(item.message)
                                .font(.system(size: 12))
                                .foregroundStyle(
                                    item.outcome == .moved
                                        ? Brand.mint : Brand.amber
                                )
                        }
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )

                        Divider()
                    }
                }
            }
            .frame(maxHeight: 190)

            Notice(
                title: "Put Back is in History",
                message: "Items can be restored while they remain identifiable in Trash."
            )

            HStack {
                Button("View History") {
                    model.report = nil
                    model.destination = .history
                }

                Spacer()

                Button("Done") {
                    model.report = nil
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(28)
        .frame(width: 500)
        .background(Brand.background)
    }
}
