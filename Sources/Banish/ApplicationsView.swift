import SwiftUI
import BanishCore

struct ApplicationsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let app = model.selectedApp {
            ReviewView(app: app)
        } else {
            browser
        }
    }

    private var browser: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack {
                PageHeading(
                    title: "Applications",
                    subtitle: "See what each app leaves behind."
                )

                Spacer()

                Button {
                    model.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(model.loading)
            }

            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)

                    TextField(
                        "Search applications",
                        text: $model.search
                    )
                    .textFieldStyle(.plain)

                    if !model.search.isEmpty {
                        Button {
                            model.search = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 39)
                .surface(11)

                Picker("Sort", selection: $model.sort) {
                    ForEach(AppSort.allCases, id: \.self) {
                        Text($0.rawValue).tag($0)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 145)
            }

            if !model.inventoryWarnings.isEmpty {
                Notice(
                    title: "Some applications could not be inspected",
                    message: model.inventoryWarnings
                        .joined(separator: " "),
                    symbol: "exclamationmark.triangle.fill",
                    color: Brand.amber
                )
            }

            if model.loading && model.apps.isEmpty {
                LoadingState(
                    title: "Discovering your apps",
                    subtitle: "Reading application metadata and estimated sizes."
                )
            } else if model.visibleApps.isEmpty {
                ContentUnavailableView(
                    "No matching applications",
                    systemImage: "magnifyingglass",
                    description: Text(
                        "Try a different application name or bundle identifier."
                    )
                )
            } else {
                HStack {
                    Text("\(model.visibleApps.count) APPLICATIONS")
                    Spacer()
                    Text("ESTIMATED SIZE")
                        .padding(.trailing, 32)
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)

                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(model.visibleApps) { app in
                            ApplicationRow(app: app)
                        }
                    }
                    .padding(1)
                }
                .scrollIndicators(.automatic)

                HStack(spacing: 7) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Brand.mint)

                    Text("Local scanning. Nothing moves without your approval.")

                    Spacer()

                    if model.loading {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
        }
        .padding(28)
    }
}

struct ApplicationRow: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    @StateObject private var hover = LocalState(false)

    var body: some View {
        Button {
            model.inspect(app)
        } label: {
            HStack(spacing: 14) {
                ApplicationIcon(app: app, size: 43)

                VStack(alignment: .leading, spacing: 5) {
                    Text(app.name)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)

                    Text("Version \(app.version)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if app.protected {
                    Tag(
                        text: "Protected",
                        color: .secondary,
                        symbol: "lock.fill"
                    )
                } else if model.isRunning(app) {
                    Tag(
                        text: "Running",
                        color: Brand.mint,
                        symbol: "circle.fill"
                    )
                }

                Text(formattedBytes(app.bytes))
                    .font(.system(
                        size: 13,
                        weight: .medium,
                        design: .rounded
                    ))
                    .monospacedDigit()
                    .frame(width: 92, alignment: .trailing)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(
                        hover.value ? Brand.lavender : Color.secondary
                    )
                    .opacity(app.protected ? 0 : 1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(
                    cornerRadius: 14,
                    style: .continuous
                )
                .fill(
                    hover.value && !app.protected
                        ? Brand.violet.opacity(0.12)
                        : Color.white.opacity(0.036)
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(
                        hover.value && !app.protected
                            ? Brand.violet.opacity(0.32)
                            : Color.white.opacity(0.055),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(app.protected)
        .onHover { hover.value = $0 }
        .help(
            app.protected
                ? "This application cannot be removed by Banish."
                : "Scan \(app.name)"
        )
        .contextMenu {
            Button("Show in Finder") {
                model.reveal(app.url)
            }
        }
    }
}
