import Foundation
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum AutoBackupFrequency: String, CaseIterable, Identifiable {
    case daily, weekly, monthly

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var interval: TimeInterval {
        switch self {
        case .daily: 24 * 60 * 60
        case .weekly: 7 * 24 * 60 * 60
        case .monthly: 30 * 24 * 60 * 60
        }
    }
}

enum BackupLocation: String {
    case onDevice
    /// A folder the user picked in Files, usually in iCloud Drive.
    case linkedFolder
}

struct BackupFile: Identifiable, Hashable {
    let url: URL
    let name: String
    let date: Date
    let size: Int64?
    let location: BackupLocation

    var id: URL { url }
    var isAutomatic: Bool { name.hasPrefix(BackupService.automaticPrefix) }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { .init(regularFileWithContents: data) }
}

/// Where `LedgerBackup` files are kept, and when automatic ones are made.
/// File access can wait on iCloud, so call everything that isn't `@MainActor` away from the main thread.
struct BackupService {
    enum Keys {
        static let lastBackup = "lastBackupAt"
        static let isAutomatic = "autoBackupEnabled"
        static let frequency = "autoBackupFrequency"
        static let location = "autoBackupLocation"
        static let lastAutomaticBackup = "autoBackupLastAt"
        static let lastError = "autoBackupLastError"
        static let folderBookmark = "backupFolderBookmark"
        static let folderName = "backupFolderName"
    }

    enum FolderError: LocalizedError {
        case unavailable
        var errorDescription: String? { "The linked backup folder can’t be reached. Choose it again in Backup & Restore." }
    }

    enum AutomaticResult { case saved, nothingToSave, failed, alreadyRunning }

    static let manualPrefix = "MoneyFinder-Backup-"
    static let automaticPrefix = "MoneyFinder-Auto-"
    static let automaticBackupsToKeep = 10

    var defaults = CapturePreferences.defaults
    var deviceFolder = Self.defaultDeviceFolder

    /// In Documents, so the Files app shows it under On My iPhone › MoneyFinder.
    static var defaultDeviceFolder: URL {
#if DEBUG
        if let directory = SimulatorTestSupport.directory { return directory.appending(path: "Backups") }
#endif
        return .documentsDirectory.appending(path: "Backups")
    }

    static func fileName(automatic: Bool, date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return (automatic ? automaticPrefix : manualPrefix) + formatter.string(from: date) + ".json"
    }

    // MARK: Creating

    /// Reads the ledger on a background context, so a large one doesn't freeze the app.
    @MainActor
    static func snapshot(of context: ModelContext) async throws -> LedgerBackup {
        if context.hasChanges { try context.save() }
        let container = context.container
        return try await Task.detached(priority: .userInitiated) {
            try LedgerBackup(of: ModelContext(container))
        }.value
    }

    /// Returns the new file's name.
    @discardableResult
    func write(_ backup: LedgerBackup, to location: BackupLocation, automatic: Bool = false, now: Date = .now) throws -> String {
        let data = try backup.encoded()
        let name = Self.fileName(automatic: automatic, date: now)
        try withFolder(at: location) { folder in
            try Self.coordinateWriting(at: folder.appending(path: name), options: .forReplacing) {
                try data.write(to: $0, options: .atomic)
            }
        }
        defaults.set(now.timeIntervalSinceReferenceDate, forKey: Keys.lastBackup)
        if automatic { removeOldAutomaticBackups(at: location) }
        return name
    }

    // MARK: Automatic backups

    @MainActor private static var isRunning = false

    /// Call when the user leaves the app.
    @MainActor
    func backUpAutomaticallyIfDue(from context: ModelContext, now: Date = .now) async {
        guard defaults.bool(forKey: Keys.isAutomatic), isAutomaticBackupDue(at: now) else { return }
        await backUpAutomatically(from: context, now: now)
    }

    func isAutomaticBackupDue(at now: Date) -> Bool {
        guard let last = defaults.object(forKey: Keys.lastAutomaticBackup) as? Double else { return true }
        let frequency = AutoBackupFrequency(rawValue: defaults.string(forKey: Keys.frequency) ?? "") ?? .weekly
        // A negative time means the clock was set back. Waiting for it to catch up could take years.
        return !(0..<frequency.interval).contains(now.timeIntervalSinceReferenceDate - last)
    }

    /// An empty ledger isn't backed up: after a reinstall, it would push the useful backups out of the folder.
    @MainActor
    @discardableResult
    func backUpAutomatically(from context: ModelContext, now: Date = .now) async -> AutomaticResult {
        guard !Self.isRunning else { return .alreadyRunning }
        Self.isRunning = true
        defer { Self.isRunning = false }

        // Without this, iOS suspends the app seconds after the user leaves it. If the time runs out, there's no
        // partial file, and the backup is still due the next time.
        var backgroundTask = UIBackgroundTaskIdentifier.invalid
        let endBackgroundTask: @MainActor @Sendable () -> Void = {
            guard backgroundTask != .invalid else { return }
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Backup", expirationHandler: endBackgroundTask)
        defer { endBackgroundTask() }

        do {
            let backup = try await Self.snapshot(of: context)
            guard backup.hasData else { return .nothingToSave }
            let location = BackupLocation(rawValue: defaults.string(forKey: Keys.location) ?? "") ?? .onDevice
            try await Task.detached(priority: .userInitiated) {
                _ = try write(backup, to: location, automatic: true, now: now)
            }.value
            defaults.set(now.timeIntervalSinceReferenceDate, forKey: Keys.lastAutomaticBackup)
            defaults.removeObject(forKey: Keys.lastError)
            return .saved
        } catch {
            defaults.set(error.localizedDescription, forKey: Keys.lastError)
            return .failed
        }
    }

    private func removeOldAutomaticBackups(at location: BackupLocation) {
        // Names end in the date and time, so they sort by age even after iCloud changes a file's dates.
        let old = files(at: location).filter(\.isAutomatic).sorted { $0.name > $1.name }
            .dropFirst(Self.automaticBackupsToKeep)
        for file in old { try? delete(file) }
    }

    // MARK: Linked folder

    /// Remembers a folder picked in Files. The bookmark keeps access to it after the app restarts.
    func linkFolder(_ url: URL) throws {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        defaults.set(try url.bookmarkData(), forKey: Keys.folderBookmark)
        defaults.set(Self.displayName(of: url), forKey: Keys.folderName)
    }

    /// The backups in the folder stay there.
    func unlinkFolder() {
        defaults.removeObject(forKey: Keys.folderBookmark)
        defaults.removeObject(forKey: Keys.folderName)
        defaults.removeObject(forKey: Keys.location)
        defaults.removeObject(forKey: Keys.lastError)
    }

    private func linkedFolder() -> URL? {
        guard let bookmark = defaults.data(forKey: Keys.folderBookmark) else { return nil }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale),
              // A bookmark follows its folder into Recently Deleted, where new backups would be lost.
              !url.pathComponents.contains(".Trash") else { return nil }
        if isStale { try? linkFolder(url) }
        return url
    }

    private static func displayName(of url: URL) -> String {
        guard url.path.contains("/Mobile Documents/") else { return url.lastPathComponent }
        return url.lastPathComponent == "com~apple~CloudDocs" ? "iCloud Drive" : "iCloud Drive › \(url.lastPathComponent)"
    }

    // MARK: Files

    /// Newest first. A linked folder that can't be reached is left out.
    func files() -> [BackupFile] {
        (files(at: .onDevice) + files(at: .linkedFolder)).sorted { ($0.date, $0.name) > ($1.date, $1.name) }
    }

    private func files(at location: BackupLocation) -> [BackupFile] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        return (try? withFolder(at: location) { folder in
            try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)).compactMap { url in
                var name = url.lastPathComponent
                // Older iOS versions list a file that is only in iCloud as ".Name.json.icloud".
                if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
                // Not only our two prefixes: exports used to be named "MoneyFinder Backup 2026-12-18.json".
                guard name.hasPrefix("MoneyFinder"), name.hasSuffix(".json") else { return nil }
                let values = try? url.resourceValues(forKeys: keys)
                return BackupFile(
                    url: folder.appending(path: name), name: name, date: values?.contentModificationDate ?? .distantPast,
                    size: values?.fileSize.map(Int64.init), location: location)
            }
        }) ?? []
    }

    func read(_ file: BackupFile) throws -> LedgerBackup {
        try withFolder(at: file.location) { _ in try Self.read(contentsOf: file.url) }
    }

    /// Downloads the file from iCloud first if needed.
    static func read(contentsOf url: URL) throws -> LedgerBackup {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try Data(contentsOf: url) }
        }
        guard let data = try result?.get() else { throw coordinationError ?? CocoaError(.fileReadUnknown) }
        return try LedgerBackup.decoded(from: data)
    }

    func delete(_ file: BackupFile) throws {
        try withFolder(at: file.location) { _ in
            try Self.coordinateWriting(at: file.url, options: .forDeleting) { try FileManager.default.removeItem(at: $0) }
        }
    }

    /// A linked folder can only be used while access to it is held.
    private func withFolder<Value>(at location: BackupLocation, _ body: (URL) throws -> Value) throws -> Value {
        switch location {
        case .onDevice:
            try FileManager.default.createDirectory(at: deviceFolder, withIntermediateDirectories: true)
            return try body(deviceFolder)
        case .linkedFolder:
            guard let folder = linkedFolder() else { throw FolderError.unavailable }
            let hasAccess = folder.startAccessingSecurityScopedResource()
            defer { if hasAccess { folder.stopAccessingSecurityScopedResource() } }
            return try body(folder)
        }
    }

    private static func coordinateWriting(
        at url: URL, options: NSFileCoordinator.WritingOptions, _ body: (URL) throws -> Void
    ) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { url in
            result = Result { try body(url) }
        }
        guard let result else { throw coordinationError ?? CocoaError(.fileWriteUnknown) }
        try result.get()
    }
}
