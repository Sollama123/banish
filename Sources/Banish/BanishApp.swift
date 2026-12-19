import SwiftUI
import BanishCore

@main
struct BanishApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Banish", id: "main") {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(Brand.violet)
                .frame(minWidth: 890, minHeight: 610)
        }
        .defaultSize(width: 1080, height: 750)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("Banish") {
                Button("Applications") {
                    model.destination = .apps
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("History") {
                    model.destination = .history
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Storage") {
                    model.destination = .storage
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("Junk Cleanup") {
                    model.destination = .junk
                }
                .keyboardShortcut("4", modifiers: .command)

                Button("Possible Leftovers") {
                    model.destination = .orphans
                }
                .keyboardShortcut("5", modifiers: .command)

                Button("Settings") {
                    model.destination = .settings
                }
                .keyboardShortcut(",", modifiers: .command)

                Divider()

                Button("Refresh Applications") {
                    model.refresh()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 207)


            Divider()
                .overlay(.white.opacity(0.05))

            ZStack {
                Brand.background

                RadialGradient(
                    colors: [
                        Brand.violet.opacity(0.085),
                        Color.clear
                    ],
                    center: .topTrailing,
                    startRadius: 0,
                    endRadius: 530
                )
                .allowsHitTesting(false)

                switch model.destination {
                case .apps:
                    ApplicationsView()
                case .storage:
                    StorageView()
                case .junk:
                    JunkView()
                case .orphans:
                    OrphanView()
                case .history:
                    HistoryView()
                case .settings:
                    AccessSettingsView()
                }
            }
            .sheet(item: $model.cleanupRequest) { request in
                CleanupConfirmationView(request: request)
            }
        }
        .background(Brand.background)
        .onAppear {
            model.start()
        }
        .alert(
            "Banish",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: {
                    if !$0 { model.errorMessage = nil }
                }
            )
        ) {
            Button("OK") {
                model.errorMessage = nil
            }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .sheet(item: $model.report) { report in
            ReportView(report: report)
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 11) {
                BanishMark(size: 36)

                Text("Banish")
                    .font(.system(
                        size: 22,
                        weight: .bold,
                        design: .rounded
                    ))
            }
            .padding(.horizontal, 12)
            .padding(.top, 45)
            .padding(.bottom, 29)

            Text("LIBRARY")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
                .padding(.bottom, 5)

            sidebarButton(.apps)
            sidebarButton(.storage)

            Text("CLEANUP")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
                .padding(.top, 14)
                .padding(.bottom, 1)

            sidebarButton(.junk)
            sidebarButton(.orphans)

            Text("RECORDS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 14)
                .padding(.top, 14)
                .padding(.bottom, 1)

            sidebarButton(.history)

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(Brand.mint)

                    Text("Private by design")
                        .font(.system(size: 11, weight: .semibold))
                }

                Text("No tracking. No accounts.\nEverything stays on your Mac.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(13)
            .padding(.bottom, 10)

            sidebarButton(.settings)

            HStack {
                Text("v0.1.0")
                Spacer()
                Text("PRE-ALPHA")
            }
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 13)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    private func sidebarButton(
        _ destination: Destination
    ) -> some View {
        let active = model.destination == destination

        return Button {
            model.destination = destination
        } label: {
            HStack(spacing: 11) {
                Image(systemName: destination.symbol)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 20)

                Text(destination.label)
                    .font(.system(
                        size: 13,
                        weight: active ? .semibold : .medium
                    ))

                Spacer()

                if destination == .apps && !model.apps.isEmpty {
                    Text("\(model.apps.count)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(
                active ? Brand.lavender : Color.primary.opacity(0.77)
            )
            .padding(.horizontal, 13)
            .frame(height: 41)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(
                        active
                            ? Brand.violet.opacity(0.16)
                            : Color.clear
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.executing)
    }
}
