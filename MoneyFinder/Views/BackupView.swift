import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct BackupView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage(CapturePreferences.lastBackupKey, store: CapturePreferences.defaults) private var lastBackup = 0.0
    @State private var file: BackupFile?
    @State private var isWorking = false
    @State private var showsImporter = false
    @State private var pendingRestore: LedgerBackup?
    @State private var resultTitle = ""
    @State private var resultMessage: String?

    var body: some View {
        Form {
            Section {
                Button { Task { await export() } } label: { Label("Back Up Now", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("backUpNow")
                if lastBackup > 0 {
                    LabeledContent("Last backup", value: Date(timeIntervalSinceReferenceDate: lastBackup)
                        .formatted(date: .abbreviated, time: .shortened))
                }
            } footer: {
                Text("Saves transactions with their images, accounts, planned payments, budgets and categories to one file. Keep it somewhere safe, such as iCloud Drive: anyone who can open the file can read it. Screenshots waiting for review and AI service keys aren’t included.")
            }
            Section {
                Button { showsImporter = true } label: { Label("Restore from Backup…", systemImage: "arrow.counterclockwise") }
                    .accessibilityIdentifier("restoreBackup")
            } footer: {
                Text("Restoring replaces everything currently in MoneyFinder.")
            }
            if isWorking { ProgressView("Working…") }
        }
        .disabled(isWorking)
        .navigationTitle("Backup & Restore")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }),
            document: file, contentType: .json, defaultFilename: "MoneyFinder Backup \(Self.today)"
        ) { result in
            switch result {
            case .success: lastBackup = Date.now.timeIntervalSinceReferenceDate
            case .failure(let error): show("Backup Not Saved", error.localizedDescription)
            }
        }
        .fileImporter(isPresented: $showsImporter, allowedContentTypes: [.json]) { result in
            Task { await read(result) }
        }
        // An alert, because confirmation dialogs on recent iOS versions don't show their Cancel button.
        .alert(
            "Replace everything with this backup?",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            presenting: pendingRestore
        ) { backup in
            Button("Replace Everything", role: .destructive) { restore(backup) }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text("Backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened)): \(backup.summary).\n\nWhat’s in MoneyFinder now will be deleted. You can’t undo this, so back up first if you may need it.")
        }
        .alert(resultTitle, isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
    }

    /// The local date. The ISO 8601 style is UTC by default, which is often still yesterday or already tomorrow.
    private static var today: String {
        Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .autoupdatingCurrent).year().month().day())
    }

    private func show(_ title: String, _ message: String) {
        resultTitle = title
        resultMessage = message
    }

    private func export() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let backup = try LedgerBackup(of: modelContext)
            file = BackupFile(data: try await Task.detached { try backup.encoded() }.value)
        } catch {
            show("Backup Not Created", "Your data is unchanged. \(error.localizedDescription)")
        }
    }

    private func read(_ result: Result<URL, Error>) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let url = try result.get()
            pendingRestore = try await Task.detached {
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                return try LedgerBackup.decoded(from: Data(contentsOf: url))
            }.value
        } catch {
            show("Couldn’t Open Backup", error.localizedDescription)
        }
    }

    private func restore(_ backup: LedgerBackup) {
        do {
            try backup.restore(in: modelContext)
            show("Backup Restored", "MoneyFinder now has \(backup.summary).")
        } catch {
            show("Backup Not Restored", "Your data is unchanged. \(error.localizedDescription)")
        }
    }
}
