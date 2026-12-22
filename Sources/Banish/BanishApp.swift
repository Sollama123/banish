import SwiftUI
import BanishCore

@main
enum Launcher {
    static func main() async {
        // Draws the screens to PNG files from a fake Mac, without opening a window.
        if let folder = ProcessInfo.processInfo.environment["BANISH_RENDER"] {
            await Render.run(into: URL(fileURLWithPath: folder))
        } else {
            BanishApp.main()
        }
    }
}

struct BanishApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Banish", id: "main") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 820, minHeight: 520)
                .onAppear { model.start() }
        }
        .defaultSize(width: 1000, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open App…") { model.chooseApp() }
                    .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Put Back Last Removal") { model.undoLast() }
                    .keyboardShortcut("z", modifiers: .command)
            }
            CommandMenu("Go") {
                ForEach(Array(Tab.allCases.enumerated()), id: \.element) { index, tab in
                    Button(tab.rawValue) { model.tab = tab }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
                Button("Refresh") {
                    model.refresh()
                    if model.tab == .leftovers { model.loadLeftovers() }
                }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Move to Trash…") { model.requestRemoval() }
                    .keyboardShortcut(.delete, modifiers: .command)
            }
        }

        Settings {
            SettingsView().environmentObject(model)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $model.tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(8)
            Divider()

            if !model.inventoryWarnings.isEmpty {
                Banner(text: model.inventoryWarnings.joined(separator: " "))
                    .padding(8)
            }

            switch model.tab {
            case .apps: AppsView()
            case .leftovers: LeftoversView()
            case .history: HistoryView()
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .dropDestination(for: URL.self) { urls, _ in
            guard let app = urls.first(where: { $0.pathExtension.lowercased() == "app" }) else { return false }
            model.open(app)
            return true
        }
        .confirmationDialog(confirmTitle, isPresented: $model.confirming) {
            Button("Move to Trash", role: .destructive) { model.remove() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only the ticked items move. You can put them back until you empty the Trash.")
        }
        .alert("Quit \(model.selectedApp?.name ?? "the app") first?", isPresented: $model.quitPrompt) {
            Button("Quit") { model.quitSelected() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Save your work. Banish asks it to quit and never forces it.")
        }
        .alert("Banish", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
    }

    private var confirmTitle: String {
        let plan = model.tab == .leftovers ? model.leftoverPlan : model.plan
        let size = formattedBytes(plan.compactMap(\.bytes).reduce(0, +))
        return "Move \(plan.count) item\(plan.count == 1 ? "" : "s") (\(size)) to the Trash?"
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "development build"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Full Disk Access").font(.headline)
            Text("Banish works without it. macOS may then hide or refuse some app data, such as sandbox containers, and the Trash. To allow it: open the settings below, press +, choose Banish, then quit and reopen Banish.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open Full Disk Access Settings") { model.openFullDiskAccess() }
                Button("Show Banish in Finder") { model.reveal(Bundle.main.bundleURL) }
            }
            Divider()
            Text("Banish \(version). Free and open source. No accounts, tracking or network access. Nothing is permanently deleted.")
                .fixedSize(horizontal: false, vertical: true)
            Text("History: ~/Library/Application Support/Banish/history.json")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(20)
        .frame(width: 460)
    }
}
