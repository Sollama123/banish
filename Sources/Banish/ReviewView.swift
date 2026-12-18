import SwiftUI
import BanishCore

struct ReviewView: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            Button {
                model.back()
            } label: {
                Label(
                    "Applications",
                    systemImage: "chevron.left"
                )
                .foregroundStyle(Brand.lavender)
                .font(.system(size: 13, weight: .medium))
            }
            .buttonStyle(.plain)
            .disabled(model.executing)

            if model.scanning {
                LoadingState(
                    title: "Scanning \(app.name)",
                    subtitle: "Matching application files and checking ownership.",
                    cancel: { model.back() }
                )
            } else if model.executing {
                LoadingState(
                    title: "Moving approved items",
                    subtitle: "Recording each result in your local history."
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        hero

                        if !model.warnings.isEmpty {
                            Notice(
                                title: "Partial scan coverage",
                                message: model.warnings
                                    .joined(separator: " "),
                                symbol: "exclamationmark.triangle.fill",
                                color: Brand.amber
                            )

                            Button("Review access settings") {
                                model.destination = .settings
                            }
                            .buttonStyle(.link)
                        }

                        HStack {
                            Text("Review files")
                                .font(.system(
                                    size: 18,
                                    weight: .semibold,
                                    design: .rounded
                                ))

                            Spacer()

                            Button("Restore safe defaults") {
                                model.selectedIDs = Set(
                                    model.candidates
                                        .filter(\.preselected)
                                        .map(\.id)
                                )
                            }
                            .buttonStyle(.link)
                        }

                        Text(
                            "Only high-confidence, low-risk items are selected. Review anything that may contain personal data."
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                        ForEach(Category.allCases, id: \.self) {
                            category in
                            let items = model.candidates.filter {
                                $0.category == category
                            }

                            if !items.isEmpty {
                                VStack(spacing: 0) {
                                    ForEach(items) { item in
                                        CandidateRow(item: item)

                                        if item.id != items.last?.id {
                                            Divider()
                                                .padding(.leading, 65)
                                        }
                                    }
                                }
                                .surface()
                            }
                        }

                        Notice(
                            title: "You stay in control",
                            message: "Banish moves approved items to Trash. Put Back is available while the recorded items remain there.",
                            symbol: "lock.shield.fill",
                            color: Brand.mint
                        )

                        Text(
                            "This scan covers supported application locations, not every possible leftover. Sizes are estimates, not immediately reclaimed storage."
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(1)
                }

                summary
            }
        }
        .padding(28)
        .sheet(isPresented: $model.confirmation) {
            ConfirmationView(app: app)
        }
        .alert(
            "Quit \(app.name)?",
            isPresented: $model.quitPrompt
        ) {
            Button("Cancel", role: .cancel) {}
            Button("Quit Normally") {
                model.requestQuit()
            }
        } message: {
            Text(
                "Save any open work first. Banish will request a normal quit and will not force the app to close."
            )
        }
    }

    private var hero: some View {
        HStack(spacing: 18) {
            ApplicationIcon(app: app, size: 72)

            VStack(alignment: .leading, spacing: 6) {
                Text(app.name)
                    .font(.system(
                        size: 25,
                        weight: .bold,
                        design: .rounded
                    ))

                Text(app.bundleID)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                Text("Version \(app.version)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text("≈ \(formattedBytes(model.footprintBytes))")
                    .font(.system(
                        size: 24,
                        weight: .bold,
                        design: .rounded
                    ))
                    .foregroundStyle(Brand.lavender)

                Text("Known footprint")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(21)
        .background(
            LinearGradient(
                colors: [
                    Brand.violet.opacity(0.14),
                    Brand.violet.opacity(0.035)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 19))
        .overlay(
            RoundedRectangle(cornerRadius: 19)
                .stroke(Brand.violet.opacity(0.21))
        )
    }

    private var summary: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(model.plan.count) items selected")
                    .font(.system(size: 14, weight: .semibold))

                Text(
                    "≈ \(formattedBytes(model.selectedBytes)) known size" +
                    (model.plan.contains { $0.bytes == nil }
                        ? " + unknown items" : "")
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                model.reviewRemoval()
            } label: {
                HStack(spacing: 9) {
                    Text("Review Removal")
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.plan.isEmpty)
        }
        .padding(.top, 8)
    }
}

struct CandidateRow: View {
    @EnvironmentObject private var model: AppModel
    let item: Candidate

    private var selected: Binding<Bool> {
        Binding(
            get: {
                model.selectedIDs.contains(item.id)
            },
            set: { enabled in
                if enabled {
                    model.selectedIDs.insert(item.id)
                } else {
                    model.selectedIDs.remove(item.id)
                }
            }
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Toggle("", isOn: selected)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(item.eligibility == .blocked)
                .accessibilityLabel(item.category.rawValue)
                .padding(.top, 8)

            Image(systemName: item.category.symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Brand.lavender)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Brand.violet.opacity(0.13))
                )

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(item.category.rawValue)
                        .font(.system(size: 14, weight: .semibold))

                    Spacer()

                    Text(formattedBytes(item.bytes))
                        .font(.system(
                            size: 13,
                            weight: .semibold,
                            design: .rounded
                        ))
                }

                Text(abbreviated(item.url))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                Text(item.reason)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 7) {
                    Tag(
                        text: item.confidence.rawValue + " confidence",
                        color: item.confidence == .high
                            ? Brand.mint : Brand.amber
                    )

                    if item.eligibility == .manual {
                        Tag(
                            text: "Review manually",
                            color: Brand.amber
                        )
                    }

                    if item.eligibility == .blocked {
                        Tag(
                            text: "Protected",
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
                }
                .padding(.top, 3)
            }
        }
        .padding(16)
    }
}

struct ConfirmationView: View {
    @EnvironmentObject private var model: AppModel
    let app: InstalledApp

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                ApplicationIcon(app: app, size: 51)

                VStack(alignment: .leading, spacing: 5) {
                    Text("Move to Trash?")
                        .font(.system(
                            size: 23,
                            weight: .bold,
                            design: .rounded
                        ))

                    Text(
                        "\(model.plan.count) items · ≈ \(formattedBytes(model.selectedBytes)) known size"
                    )
                    .foregroundStyle(.secondary)
                }
            }

            Text("Only the items listed below will be moved.")
                .font(.system(size: 13))

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.plan) { item in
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

                            Text(
                                "\(item.confidence.rawValue): \(item.reason)"
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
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
                message: "Put Back cannot recover items after Trash is emptied, and it will never overwrite existing files.",
                symbol: "arrow.uturn.backward.circle.fill"
            )

            HStack {
                Button("Cancel") {
                    model.confirmation = false
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    model.execute()
                } label: {
                    Label("Move to Trash", systemImage: "trash")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(27)
        .frame(width: 545)
        .background(Brand.background)
    }
}
