import SwiftData
import XCTest
@testable import MoneyFinder

@MainActor
final class BackupServiceTests: XCTestCase {
    private let usd = CurrencyProfile(code: "USD", fractionDigits: 2)
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let day: TimeInterval = 24 * 60 * 60
    private var container: ModelContainer!
    private var folder: URL!
    private var service: BackupService!

    override func setUp() async throws {
        container = try LedgerStore.makeContainer(ModelConfiguration(isStoredInMemoryOnly: true))
        folder = URL.temporaryDirectory.appending(path: "BackupServiceTests-\(UUID().uuidString)")
        let linked = folder.appending(path: "Linked")
        try FileManager.default.createDirectory(at: linked, withIntermediateDirectories: true)
        let suite = "BackupServiceTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        service = BackupService(defaults: defaults, deviceFolder: folder.appending(path: "Device"))
        addTeardownBlock { [folder] in
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder!)
        }
    }

    private var linkedFolder: URL { folder.appending(path: "Linked") }

    private func addAccount() throws {
        container.mainContext.insert(Account(name: "Bank", profile: usd))
        try container.mainContext.save()
    }

    func testBackupsAreListedReadAndDeleted() async throws {
        try addAccount()
        let backup = try await BackupService.snapshot(of: container.mainContext)
        let name = try service.write(backup, to: .onDevice, now: start)
        XCTAssertTrue(name.hasPrefix("MoneyFinder-Backup-") && name.hasSuffix(".json"), name)
        // An export from an earlier version is listed; other files aren't.
        try backup.encoded().write(to: service.deviceFolder.appending(path: "MoneyFinder Backup 2026-12-18.json"))
        try Data("{}".utf8).write(to: service.deviceFolder.appending(path: "Something else.json"))
        XCTAssertEqual(Set(service.files().map(\.name)), [name, "MoneyFinder Backup 2026-12-18.json"])

        let file = try XCTUnwrap(service.files().first { $0.name == name })
        XCTAssertFalse(file.isAutomatic)
        XCTAssertEqual(file.location, .onDevice)
        XCTAssertGreaterThan(file.size ?? 0, 0)
        XCTAssertEqual(try service.read(file).accounts, try LedgerBackup.decoded(from: backup.encoded()).accounts)
        try service.delete(file)
        XCTAssertEqual(service.files().map(\.name), ["MoneyFinder Backup 2026-12-18.json"])
    }

    func testAutomaticBackupsRunOnlyWhenOnAndDue() async throws {
        try addAccount()
        let context = container.mainContext
        await service.backUpAutomaticallyIfDue(from: context, now: start)
        XCTAssertTrue(service.files().isEmpty, "They are off until the user turns them on")

        service.defaults.set(true, forKey: BackupService.Keys.isAutomatic)
        await service.backUpAutomaticallyIfDue(from: context, now: start)
        XCTAssertEqual(service.files().map(\.isAutomatic), [true])
        await service.backUpAutomaticallyIfDue(from: context, now: start + 6 * day)
        XCTAssertEqual(service.files().count, 1, "Weekly unless the user chooses otherwise")
        await service.backUpAutomaticallyIfDue(from: context, now: start + 7 * day)
        XCTAssertEqual(service.files().count, 2)

        service.defaults.set(AutoBackupFrequency.daily.rawValue, forKey: BackupService.Keys.frequency)
        XCTAssertFalse(service.isAutomaticBackupDue(at: start + 7.5 * day))
        XCTAssertTrue(service.isAutomaticBackupDue(at: start + 8 * day))
        XCTAssertTrue(service.isAutomaticBackupDue(at: start), "The clock was set back")
    }

    func testAnEmptyLedgerIsNotBackedUpAutomatically() async {
        let result = await service.backUpAutomatically(from: container.mainContext, now: start)
        XCTAssertEqual(result, .nothingToSave)
        XCTAssertTrue(service.files().isEmpty)
        XCTAssertTrue(service.isAutomaticBackupDue(at: start), "It runs as soon as there is something to save")
    }

    func testOnlyTheNewestAutomaticBackupsAreKept() async throws {
        try addAccount()
        let manual = try await service.write(BackupService.snapshot(of: container.mainContext), to: .onDevice, now: start - day)
        var names: [String] = []
        for offset in 0..<12 {
            let now = start + Double(offset) * day
            await service.backUpAutomatically(from: container.mainContext, now: now)
            names.append(BackupService.fileName(automatic: true, date: now))
        }
        XCTAssertEqual(Set(service.files().map(\.name)), Set(names.suffix(BackupService.automaticBackupsToKeep) + [manual]))
    }

    func testLinkedFolderReceivesBackupsUntilItIsUnlinked() async throws {
        try addAccount()
        try service.linkFolder(linkedFolder)
        XCTAssertEqual(service.defaults.string(forKey: BackupService.Keys.folderName), "Linked")
        service.defaults.set(BackupLocation.linkedFolder.rawValue, forKey: BackupService.Keys.location)
        let result = await service.backUpAutomatically(from: container.mainContext, now: start)
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: linkedFolder.path),
                       [BackupService.fileName(automatic: true, date: start)])
        let file = try XCTUnwrap(service.files().first)
        XCTAssertEqual(file.location, .linkedFolder)
        XCTAssertEqual(try service.read(file).accounts.map(\.name), ["Bank"])

        service.unlinkFolder()
        XCTAssertTrue(service.files().isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: linkedFolder.path).count, 1, "The files stay")
        await service.backUpAutomatically(from: container.mainContext, now: start + 7 * day)
        XCTAssertEqual(service.files().map(\.location), [.onDevice])
    }

    func testAMissingLinkedFolderIsReportedAndRetried() async throws {
        try addAccount()
        try service.linkFolder(linkedFolder)
        service.defaults.set(BackupLocation.linkedFolder.rawValue, forKey: BackupService.Keys.location)
        try FileManager.default.removeItem(at: linkedFolder)
        let result = await service.backUpAutomatically(from: container.mainContext, now: start)
        XCTAssertEqual(result, .failed)
        XCTAssertNotNil(service.defaults.string(forKey: BackupService.Keys.lastError))
        XCTAssertTrue(service.isAutomaticBackupDue(at: start), "A failed backup is tried again the next time")
    }
}
