import SwiftUI
import BanishCore

// MARK: - Storage

struct StorageView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                PageHeading(
                    title: "Storage",
                    subtitle: "Explore what takes up space. Only approved cleanup folders can move to Trash."
                )

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        model.storageUp()
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.storagePath == nil || model.executing)
                    .help("Enclosing folder")

                    Button {
                        model.loadStorage(
                            FileManager.default.homeDirectoryForCurrentUser
                        )
                    } label: {
                        Label("Home", systemImage: "house.fill")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.executing)

                    Button {
                        model.chooseStorageFolder()
                    } label: {
                        Label("Choose Folder…", systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.executing)

                    Button {
                        if let path = model.storagePath {
                            model.loadStorage(path)
                        }
                    } label: {
                        Label("Rescan", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.storageLoading || model.storagePath == nil || model.executing)
                }
                .padding(.top, 5)
            }

            pathBar

            if model.storageLoading {
                LoadingState(
                    title: "Measuring \(model.storagePath?.lastPathComponent ?? "folder")",
                    subtitle: "Reading folder sizes. Large folders can take a moment."
                )
            } else if let message = model.storageMessage {
                Notice(
                    title: "This folder is not available",
                    message: message,
                    symbol: "lock.fill",
                    color: Brand.amber
                )
                Spacer()
            } else if let listing = model.storageListing {
                if listing.entries.isEmpty {
                    ContentUnavailableView(
                        "This folder is empty",
                        systemImage: "folder",
                        description: Text("Nothing to inspect here.")
                    )
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        entryList(listing.entries)
                        inspector
                    }
                }
            } else {
                Spacer()
            }
        }
        .padding(28)
        .onAppear {
            model.startStorageIfNeeded()
        }
    }

    private var pathBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill")
                .foregroundStyle(Brand.lavender)

            Text(
                model.storagePath.map { abbreviated($0) } ?? "Home"
            )
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .lineLimit(1)
            .truncationMode(.middle)

            Spacer()

            if let listing = model.storageListing, !model.storageLoading {
                Text("\(listing.entries.count) ITEMS")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .surface(11)
    }

    private func entryList(_ entries: [StorageEntry]) -> some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                ForEach(entries) { entry in
                    StorageRow(entry: entry)
                }
            }
            .padding(6)
        }
        .surface()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                if let entry = model.storageSelection {
                    inspectorContent(entry)
                } else {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Inspector")
                            .font(.system(size: 13, weight: .semibold))

                        Text("Select an item to see its full path, size, and whether Banish can move it to Trash.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .surface()
        .frame(width: 255)
    }

    @ViewBuilder
    private func inspectorContent(_ entry: StorageEntry) -> some View {
        HStack(spacing: 11) {
            FileIcon(url: entry.url, size: 42)

            Text(entry.name)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
                .truncationMode(.middle)
        }

        Text(abbreviated(entry.url))
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)

        Divider()

        inspectorRow("Size", formattedBytes(entry.bytes))

        if let modified = entry.modified {
            inspectorRow(
                "Modified",
                modified.formatted(date: .abbreviated, time: .shortened)
            )
        }

        inspectorRow(
            "Kind",
            entry.isDirectory
                ? (entry.isPackage ? "Package" : "Folder")
                : "File"
        )

        if entry.isDirectory && !entry.isPackage {
            Button {
                model.loadStorage(entry.url)
            } label: {
                Label("Open Folder", systemImage: "arrow.right.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(model.executing)
        }

        Button {
            model.reveal(entry.url)
        } label: {
            Label("Show in Finder", systemImage: "magnifyingglass")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(model.executing)

        if entry.candidate != nil {
            Notice(
                title: "Inside an approved cleanup folder",
                message: "Banish can move this single item to Trash after you confirm. Put Back stays available in History.",
                symbol: "checkmark.shield.fill",
                color: Brand.mint
            )

            Button {
                model.requestStorageTrash()
            } label: {
                Label("Move to Trash…", systemImage: "trash")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.executing)
        } else if let reason = entry.blockedReason {
            Notice(
                title: "Read-only here",
                message: reason,
                symbol: "lock.fill",
                color: Brand.lavender
            )
        }
    }

    private func inspectorRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Spacer(minLength: 8)

            Text(value)
                .font(.system(size: 11, weight: .medium))
                .multilineTextAlignment(.trailing)
        }
    }
}

struct StorageRow: View {
    @EnvironmentObject private var model: AppModel
    let entry: StorageEntry

    private var selected: Bool {
        model.storageSelectedID == entry.id
    }

    var body: some View {
        Button {
            model.storageSelectedID = entry.id
        } label: {
            HStack(spacing: 11) {
                FileIcon(url: entry.url, size: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if entry.candidate == nil {
                        Text("Read-only")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }

                Spacer()

                Text(formattedBytes(entry.bytes))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(selected ? Brand.lavender : .secondary)

                if entry.isDirectory && !entry.isPackage {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Brand.violet.opacity(0.17) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .disabled(model.executing)
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                if entry.isDirectory && !entry.isPackage {
                    model.loadStorage(entry.url)
                }
            }
        )
    }
}

// MARK: - Junk Cleanup

struct JunkView: View {
    @EnvironmentObject private var model: AppModel

    private let groups: [BanishCore.Category] = [.cache, .logs]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                PageHeading(
                    title: "Junk Cleanup",
                    subtitle: "Caches and logs you can clear. Nothing is selected for you."
                )

                Spacer()

                Button {
                    model.loadJunk()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(model.junkLoading || model.executing)
                .padding(.top, 5)
            }

            if model.junkLoading {
                LoadingState(
                    title: "Measuring caches and logs",
                    subtitle: "Reading folder sizes and checking what is running."
                )
            } else if model.junkCandidates.isEmpty && model.junkLoaded {
                ContentUnavailableView(
                    "Nothing to clean",
                    systemImage: "sparkles",
                    description: Text("No removable caches or logs were found in your Library.")
                )

                if !model.junkNotes.isEmpty {
                    Notice(
                        title: "How Junk Cleanup works",
                        message: model.junkNotes.joined(separator: " ")
                    )
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if !model.junkWarnings.isEmpty {
                            Notice(
                                title: "Partial scan coverage",
                                message: model.junkWarnings.joined(separator: " "),
                                symbol: "exclamationmark.triangle.fill",
                                color: Brand.amber
                            )
                        }

                        ForEach(groups, id: \.self) { category in
                            let items = model.junkCandidates.filter {
                                $0.category == category
                            }

                            if !items.isEmpty {
                                VStack(alignment: .leading, spacing: 7) {
                                    Text(category.rawValue.uppercased())
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 6)

                                    VStack(spacing: 0) {
                                        ForEach(items) { item in
                                            JunkRow(item: item)

                                            if item.id != items.last?.id {
                                                Divider()
                                                    .padding(.leading, 63)
                                            }
                                        }
                                    }
                                    .surface()
                                }
                            }
                        }

                        if !model.junkNotes.isEmpty {
                            Notice(
                                title: "How Junk Cleanup works",
                                message: model.junkNotes.joined(separator: " "),
                                symbol: "lock.shield.fill",
                                color: Brand.mint
                            )
                        }
                    }
                    .padding(1)
                }

                summary
            }
        }
        .padding(28)
        .onAppear {
            model.startJunkIfNeeded()
        }
    }

    private var summary: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(model.junkSelection.count) items selected")
                    .font(.system(size: 14, weight: .semibold))

                Text(
                    model.junkSelection.isEmpty
                        ? "Tick the items you want to move to Trash."
                        : "≈ \(formattedBytes(model.junkSelectedBytes)) known size" +
                            (model.junkSelection.contains { $0.bytes == nil }
                                ? " + unknown items" : "")
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.requestJunkCleanup()
            } label: {
                HStack(spacing: 9) {
                    Text("Review Removal")
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.junkSelection.isEmpty || model.executing)
        }
        .padding(.top, 4)
    }
}

struct JunkRow: View {
    @EnvironmentObject private var model: AppModel
    let item: Candidate

    private var selected: Binding<Bool> {
        Binding(
            get: {
                model.junkSelectedIDs.contains(item.id)
            },
            set: { enabled in
                if enabled {
                    model.junkSelectedIDs.insert(item.id)
                } else {
                    model.junkSelectedIDs.remove(item.id)
                }
            }
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Toggle("", isOn: selected)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(item.eligibility == .blocked || model.executing)
                .accessibilityLabel(item.url.lastPathComponent)
                .padding(.top, 8)

            FileIcon(url: item.url, size: 34)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(item.url.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    Text(formattedBytes(item.bytes))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }

                Text(item.reason)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 7) {
                    if item.eligibility == .blocked {
                        Tag(
                            text: "Running · quit to clean",
                            color: Brand.amber,
                            symbol: "lock.fill"
                        )
                    } else {
                        Tag(
                            text: item.confidence.rawValue + " confidence",
                            color: item.confidence == .high
                                ? Brand.mint : Brand.amber
                        )

                        Tag(text: "Review manually", color: Brand.amber)
                    }

                    Spacer()

                    Button("Show in Finder") {
                        model.reveal(item.url)
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11))
                }
            }
        }
        .padding(15)
    }
}

// MARK: - Possible Leftovers

struct OrphanView: View {
    @EnvironmentObject private var model: AppModel

    private var removable: [Candidate] {
        model.orphanCandidates.filter { $0.eligibility == .manual }
    }

    private var evidence: [Candidate] {
        model.orphanCandidates.filter { $0.eligibility != .manual }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                PageHeading(
                    title: "Possible Leftovers",
                    subtitle: "Library items checked against installed apps and Banish's own uninstall history."
                )

                Spacer()

                Button {
                    model.loadOrphans()
                } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(model.orphanLoading || model.executing)
                .padding(.top, 5)
            }

            if model.orphanLoading {
                LoadingState(
                    title: "Checking for leftovers",
                    subtitle: "Comparing Library items with installed apps and your local history."
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(model.orphanNotes, id: \.self) { note in
                            Notice(
                                title: "Leftover removal is paused",
                                message: note,
                                symbol: "exclamationmark.triangle.fill",
                                color: Brand.amber
                            )
                        }

                        if !model.orphanWarnings.isEmpty {
                            Notice(
                                title: "Partial scan coverage",
                                message: model.orphanWarnings.joined(separator: " "),
                                symbol: "exclamationmark.triangle.fill",
                                color: Brand.amber
                            )
                        }

                        if model.orphanCandidates.isEmpty {
                            VStack(spacing: 14) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 38, weight: .light))
                                    .foregroundStyle(Brand.mint)

                                Text("No leftovers found")
                                    .font(.system(size: 19, weight: .semibold, design: .rounded))

                                Text("Banish only flags an item when it can attribute it to an app you removed.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 30)
                        }

                        if !removable.isEmpty {
                            sectionTitle("RECORDED BY BANISH · REVIEW BEFORE REMOVING")

                            VStack(spacing: 0) {
                                ForEach(removable) { item in
                                    OrphanRow(item: item, removable: true)

                                    if item.id != removable.last?.id {
                                        Divider()
                                            .padding(.leading, 63)
                                    }
                                }
                            }
                            .surface()
                        }

                        if !evidence.isEmpty {
                            sectionTitle("EVIDENCE ONLY · NOT REMOVABLE")

                            Text("These identifiers match no installed app, but Banish never recorded removing them. They stay read-only.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            VStack(spacing: 0) {
                                ForEach(evidence) { item in
                                    OrphanRow(item: item, removable: false)

                                    if item.id != evidence.last?.id {
                                        Divider()
                                            .padding(.leading, 63)
                                    }
                                }
                            }
                            .surface()
                        }

                        Notice(
                            title: "Why so strict?",
                            message: "An identifier alone doesn't prove an item is unused. Removal is offered only when Banish's own history recorded uninstalling that exact bundle identifier, the app is not installed now, and the app inventory was complete.",
                            symbol: "lock.shield.fill",
                            color: Brand.mint
                        )
                    }
                    .padding(1)
                }
            }
        }
        .padding(28)
        .onAppear {
            model.startOrphansIfNeeded()
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 6)
    }
}

struct OrphanRow: View {
    @EnvironmentObject private var model: AppModel
    let item: Candidate
    let removable: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            FileIcon(url: item.url, size: 34)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(item.url.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    Text(formattedBytes(item.bytes))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                }

                Text(abbreviated(item.url))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                Text(item.reason)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 7) {
                    Text(item.category.rawValue)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)

                    if removable {
                        Tag(
                            text: "Recorded in history",
                            color: Brand.mint,
                            symbol: "checkmark.seal.fill"
                        )
                    } else {
                        Tag(
                            text: "Blocked · no attribution",
                            color: .secondary,
                            symbol: "lock.fill"
                        )
                    }

                    Spacer()

                    Button("Show in Finder") {
                        model.reveal(item.url)
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11))

                    if removable {
                        Button {
                            model.requestOrphanTrash(item)
                        } label: {
                            Label("Move to Trash…", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(model.executing)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(15)
    }
}

// MARK: - Cleanup confirmation

struct CleanupConfirmationView: View {
    @EnvironmentObject private var model: AppModel
    let request: CleanupRequest

    private var totalBytes: Int64 {
        request.candidates.compactMap(\.bytes).reduce(0, +)
    }

    private var anyUnknown: Bool {
        request.candidates.contains { $0.bytes == nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Brand.lavender)
                    .frame(width: 51, height: 51)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Brand.violet.opacity(0.15))
                    )

                VStack(alignment: .leading, spacing: 5) {
                    Text("Move to Trash?")
                        .font(.system(
                            size: 23,
                            weight: .bold,
                            design: .rounded
                        ))

                    Text(
                        "\(request.candidates.count) items · ≈ \(formattedBytes(totalBytes)) known size" +
                        (anyUnknown ? " + unknown items" : "")
                    )
                    .foregroundStyle(.secondary)
                }
            }

            Text("Only the items listed below will be moved.")
                .font(.system(size: 13))

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(request.candidates) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.category.rawValue)
                                    .fontWeight(.semibold)

                                Spacer()

                                Text(formattedBytes(item.bytes))
                            }

                            Text(abbreviated(item.url))
                                .font(.system(
                                    size: 11,
                                    design: .monospaced
                                ))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(
                                "\(item.confidence.rawValue): \(item.reason)"
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(13)

                        Divider()
                    }
                }
                .surface(13)
            }
            .frame(maxHeight: 250)

            Notice(
                title: "Recovery depends on Trash",
                message: "Put Back is available in History while the recorded items remain in Trash. It will never overwrite existing files.",
                symbol: "arrow.uturn.backward.circle.fill"
            )

            HStack {
                Button("Cancel") {
                    model.cleanupRequest = nil
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    model.executeCleanup(request)
                } label: {
                    Label("Move to Trash", systemImage: "trash")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.executing)
            }
        }
        .padding(27)
        .frame(width: 545)
        .background(Brand.background)
    }
}
