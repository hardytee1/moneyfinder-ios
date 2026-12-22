import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(BackupService.Keys.lastBackup, store: CapturePreferences.defaults) private var lastBackup = 0.0
    @AppStorage(BackupService.Keys.isAutomatic, store: CapturePreferences.defaults) private var isAutomatic = false
    @AppStorage(BackupService.Keys.frequency, store: CapturePreferences.defaults) private var frequency = AutoBackupFrequency.weekly
    @AppStorage(BackupService.Keys.location, store: CapturePreferences.defaults) private var location = BackupLocation.onDevice
    @AppStorage(BackupService.Keys.lastAutomaticBackup, store: CapturePreferences.defaults) private var lastAutomaticBackup = 0.0
    @AppStorage(BackupService.Keys.lastError, store: CapturePreferences.defaults) private var lastError: String?
    @AppStorage(BackupService.Keys.folderName, store: CapturePreferences.defaults) private var folderName: String?

    @State private var files: [BackupFile] = []
    @State private var isWorking = false
    @State private var document: BackupDocument?
    @State private var showsImporter = false
    /// One importer for both, because a view presents only the last `fileImporter` applied to it.
    @State private var importsFolder = false
    @State private var pendingRestore: LedgerBackup?
    @State private var pendingDeletion: BackupFile?
    @State private var resultTitle = ""
    @State private var resultMessage: String?

    private let service = BackupService()

    var body: some View {
        List {
            backUpSection
            folderSection
            automaticSection
            restoreSection
        }
        .disabled(isWorking)
        .navigationTitle("Backup & Restore")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .refreshable { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            // Files may have been added or removed in the Files app.
            if phase == .active { Task { await refresh() } }
        }
        // An automatic backup can finish after the user is back.
        .onChange(of: lastAutomaticBackup) { Task { await refresh() } }
        .fileExporter(
            isPresented: Binding(get: { document != nil }, set: { if !$0 { document = nil } }),
            document: document, contentType: .json, defaultFilename: BackupService.fileName(automatic: false)
        ) { result in
            switch result {
            case .success:
                lastBackup = Date.now.timeIntervalSinceReferenceDate
                Task { await refresh() }
            case .failure(let error): show("Backup Not Saved", error.localizedDescription)
            }
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: importsFolder ? [.folder] : [.json]) { result in
            switch result {
            case .success(let url): if importsFolder { linkFolder(url) } else { open { try BackupService.read(contentsOf: url) } }
            case .failure(let error): show("Couldn’t Open", error.localizedDescription)
            }
        }
        // Alerts, because confirmation dialogs on recent iOS versions don't show their Cancel button.
        .alert(
            "Restore this backup?",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            presenting: pendingRestore
        ) { backup in
            Button("Merge") { restore(backup, mode: .merge) }
            Button("Replace Everything", role: .destructive) { restore(backup, mode: .replace) }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text("Backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened)): \(backup.summary).\n\nMerge adds what isn’t in MoneyFinder now. Replace deletes what’s in MoneyFinder first, and you can’t undo it.")
        }
        .alert(
            "Delete this backup?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            presenting: pendingDeletion
        ) { file in
            Button("Delete Backup", role: .destructive) { delete(file) }
            Button("Cancel", role: .cancel) {}
        } message: { file in
            Text(file.location == .linkedFolder
                ? "\(file.name) is deleted from \(folderName ?? "the linked folder"), and from every device that syncs it."
                : "\(file.name) is deleted from this iPhone.")
        }
        .alert(resultTitle, isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
        .holdsIncomingCaptures(while: isBusy)
    }

    private var isBusy: Bool {
        isWorking || document != nil || showsImporter || pendingRestore != nil || pendingDeletion != nil || resultMessage != nil
    }

    // MARK: Sections

    private var backUpSection: some View {
        Section {
            Button("Export Backup…", systemImage: "square.and.arrow.up") { export() }
                .accessibilityIdentifier("exportBackup")
            if let folderName {
                Button("Back Up to \(folderName)", systemImage: "folder") { backUp(to: .linkedFolder) }
                    .accessibilityIdentifier("backUpToFolder")
            }
            Button("Back Up on This iPhone", systemImage: "iphone") { backUp(to: .onDevice) }
                .accessibilityIdentifier("backUpOnDevice")
            if lastBackup > 0 { LabeledContent("Last backup", value: Self.text(lastBackup)) }
        } header: {
            HStack {
                Text("Back Up Now")
                if isWorking { Spacer(); ProgressView() }
            }
        } footer: {
            Text("Each backup is one file with your transactions and their images, accounts, planned payments, budgets and categories. Anyone who can open the file can read it. Screenshots waiting for review and AI service keys aren’t included.\n\nBackups on this iPhone are deleted with the app. To move to a new iPhone, export to iCloud Drive or link a folder there.")
        }
    }

    private var folderSection: some View {
        Section {
            if let folderName {
                LabeledContent("Folder", value: folderName)
                Button("Choose a Different Folder…", systemImage: "folder") { chooseFolder() }
                    .accessibilityIdentifier("chooseBackupFolder")
                Button("Unlink Folder", systemImage: "minus.circle", role: .destructive) {
                    service.unlinkFolder()
                    Task { await refresh() }
                }
                .accessibilityIdentifier("unlinkBackupFolder")
            } else {
                Button("Choose iCloud Drive Folder…", systemImage: "folder.badge.plus") { chooseFolder() }
                    .accessibilityIdentifier("chooseBackupFolder")
            }
        } header: {
            Text("iCloud Drive Folder")
        } footer: {
            Text("Link a folder in iCloud Drive, for example a new one named MoneyFinder Backups. Backups saved there sync to your other devices, so a new iPhone can restore from the same folder.")
        }
    }

    private var automaticSection: some View {
        Section {
            Toggle("Automatic Backups", isOn: $isAutomatic)
                .accessibilityIdentifier("automaticBackups")
            if isAutomatic {
                Picker("Frequency", selection: $frequency) {
                    ForEach(AutoBackupFrequency.allCases) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("automaticBackupFrequency")
                Picker("Save To", selection: $location) {
                    Text("This iPhone").tag(BackupLocation.onDevice)
                    if let folderName { Text(folderName).tag(BackupLocation.linkedFolder) }
                }
                .accessibilityIdentifier("automaticBackupLocation")
                LabeledContent("Last automatic backup", value: lastAutomaticBackup > 0 ? Self.text(lastAutomaticBackup) : "Never")
                if let lastError {
                    Label(lastError, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
                }
                Button("Run Automatic Backup Now", systemImage: "clock.arrow.circlepath") { runAutomaticBackup() }
                    .accessibilityIdentifier("runAutomaticBackup")
            }
        } header: {
            Text("Automatic")
        } footer: {
            Text("Runs when you leave MoneyFinder and a backup is due. The \(BackupService.automaticBackupsToKeep) most recent automatic backups are kept in each place. Backups you make yourself are never removed.")
        }
    }

    private var restoreSection: some View {
        Section {
            Button("Restore from File…", systemImage: "square.and.arrow.down") {
                importsFolder = false
                showsImporter = true
            }
            .accessibilityIdentifier("restoreFromFile")
            ForEach(files) { file in
                Button { open { try service.read(file) } } label: { BackupFileRow(file: file) }
                    .tint(.primary)
                    .accessibilityIdentifier("backupFile.\(file.isAutomatic ? "automatic" : "manual")")
                    .accessibilityHint("Restores this backup")
                    .swipeActions {
                        // Not a destructive role, which would remove the row before the user confirms.
                        Button("Delete", systemImage: "trash") { pendingDeletion = file }.tint(.red)
                    }
            }
        } header: {
            Text("Restore")
        } footer: {
            Text("Tap a backup to restore it. You then choose to merge it with what’s in MoneyFinder or to replace everything. Swipe to delete one.")
        }
    }

    // MARK: Actions

    private static func text(_ reference: Double) -> String {
        Date(timeIntervalSinceReferenceDate: reference).formatted(date: .abbreviated, time: .shortened)
    }

    private func show(_ title: String, _ message: String) {
        resultTitle = title
        resultMessage = message
    }

    private func refresh() async {
        files = await Task.detached { [service] in service.files() }.value
    }

    /// Runs one action at a time, and shows why it failed.
    private func perform(orShow failureTitle: String, _ action: @escaping () async throws -> Void) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            do { try await action() }
            catch { show(failureTitle, error.localizedDescription) }
        }
    }

    private func export() {
        perform(orShow: "Backup Not Created") {
            let backup = try await BackupService.snapshot(of: modelContext)
            document = BackupDocument(data: try await Task.detached { try backup.encoded() }.value)
        }
    }

    private func backUp(to location: BackupLocation) {
        perform(orShow: "Backup Not Saved") {
            let backup = try await BackupService.snapshot(of: modelContext)
            let name = try await Task.detached { [service] in try service.write(backup, to: location) }.value
            await refresh()
            show("Backup Saved", "\(name) has \(backup.summary).")
        }
    }

    private func runAutomaticBackup() {
        perform(orShow: "Backup Not Saved") {
            // A failure is shown in the section, where one from the background also appears.
            if await service.backUpAutomatically(from: modelContext) == .nothingToSave {
                show("Nothing to Back Up", "Add an account, transaction, planned payment or budget first.")
            }
        }
    }

    private func chooseFolder() {
        importsFolder = true
        showsImporter = true
    }

    private func linkFolder(_ url: URL) {
        perform(orShow: "Couldn’t Link Folder") {
            try await Task.detached { [service] in try service.linkFolder(url) }.value
            // Whoever links a folder wants backups there. The picker still offers this iPhone.
            location = .linkedFolder
            lastError = nil
            await refresh()
        }
    }

    private func open(_ read: @escaping @Sendable () throws -> LedgerBackup) {
        perform(orShow: "Couldn’t Open Backup") {
            pendingRestore = try await Task.detached { try read() }.value
        }
    }

    private func delete(_ file: BackupFile) {
        perform(orShow: "Backup Not Deleted") {
            try await Task.detached { [service] in try service.delete(file) }.value
            await refresh()
        }
    }

    private func restore(_ backup: LedgerBackup, mode: RestoreMode) {
        do {
            let summary = try backup.restore(in: modelContext, mode: mode)
            // The account being filtered by may be gone.
            router.transactionFilter = TransactionFilter()
            switch mode {
            case .merge:
                let skipped = summary.skipped == 0 ? "" : " Already in MoneyFinder and left unchanged: \(summary.skipped)."
                show("Backup Merged", "Added \(summary.added) \(summary.added == 1 ? "item" : "items").\(skipped)")
            case .replace:
                show("Backup Restored", "MoneyFinder now has \(backup.summary).")
            }
        } catch {
            show("Backup Not Restored", "Your data is unchanged. \(error.localizedDescription)")
        }
    }
}

private struct BackupFileRow: View {
    let file: BackupFile

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: file.location == .linkedFolder ? "folder" : "iphone")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
                .accessibilityLabel(file.location == .linkedFolder ? "Linked folder" : "On this iPhone")
            VStack(alignment: .leading, spacing: 2) {
                // A file that isn't downloaded yet may have no date.
                Text(file.date == .distantPast ? file.name : file.date.formatted(date: .abbreviated, time: .shortened))
                Text([file.isAutomatic ? "Automatic" : "Manual", file.size.map { $0.formatted(.byteCount(style: .file)) }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
