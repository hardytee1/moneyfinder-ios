import FoundationModels
import SwiftData
import UIKit
import XCTest
@testable import MoneyFinder

final class ScreenshotImportTests: XCTestCase {
    func testLegacyDraftWithoutCaptureMetadataLoadsConservatively() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        let folder = directory.appending(path: id.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = "{\"id\":\"\(id.uuidString)\",\"fingerprint\":\"legacy\",\"imageData\":null}".data(using: .utf8)!
        try json.write(to: folder.appending(path: "draft.json"))
        let drafts = try await ImportStore(directory: directory).drafts()
        XCTAssertEqual(drafts.count, 1)
        XCTAssertEqual(drafts[0].source, .manual)
        XCTAssertFalse(drafts[0].isPurchase)
        XCTAssertTrue(drafts[0].currencyInferred)
        XCTAssertFalse(drafts[0].extractionSucceeded)
        XCTAssertFalse(drafts[0].automaticSaveAllowed)
        XCTAssertFalse(drafts[0].automaticSaveAttempted)
        XCTAssertNil(drafts[0].accountID)
        XCTAssertFalse(drafts[0].accountChosen)
    }

    @MainActor
    func testPendingManualBytesCannotBePromotedToCapture() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ImportStore(directory: directory)
        let id = try await store.receive(fixture(), source: .manual, automaticSaveAllowed: false)
        let reusedID = try await store.receive(fixture(), source: .capture, automaticSaveAllowed: true)
        XCTAssertEqual(reusedID, id)
        let restoredDrafts = try await store.drafts()
        let draft = try XCTUnwrap(restoredDrafts.first)
        XCTAssertEqual(draft.source, .manual)
        XCTAssertFalse(draft.automaticSaveAllowed)
    }

    @MainActor
    func testAutomaticCommitRequiresSuccessfulCaptureAndRejectsDuplicates() throws {
        let container = try LedgerStore.makeContainer(ModelConfiguration(isStoredInMemoryOnly: true))
        var draft = ImportDraft(fingerprint: "automatic-fixture")
        draft.source = .capture; draft.currencyInferred = false; draft.automaticSaveAllowed = true; draft.extractionSucceeded = true; draft.isPurchase = true
        let now = Date.now
        draft.amount = "125000"; draft.currencyCode = "IDR"; draft.date = SpendingDate.canonicalDate(from: now); draft.category = "food"
        XCTAssertTrue(ImportExpenseCommit.automaticallyEligible(draft, now: now))
        try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: true, now: now, automatic: true)
        XCTAssertThrowsError(try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: true, automatic: true))
        var similar = draft; similar.fingerprint = "similar-fixture"
        XCTAssertThrowsError(try ImportExpenseCommit.save(similar, in: container.mainContext, allowSimilar: true, automatic: true))
        var attempted = draft; attempted.fingerprint = "attempted"; attempted.automaticSaveAttempted = true
        XCTAssertFalse(ImportExpenseCommit.automaticallyEligible(attempted))
        XCTAssertThrowsError(try ImportExpenseCommit.save(attempted, in: container.mainContext, allowSimilar: false, automatic: true))
        var manual = draft; manual.fingerprint = "manual"; manual.source = .manual; manual.automaticSaveAllowed = false
        XCTAssertFalse(ImportExpenseCommit.automaticallyEligible(manual))
    }
    @MainActor
    func testAutomaticCommitDoesNotWriteOptedOutFailedOrUnpaidDrafts() throws {
        let container = try LedgerStore.makeContainer(ModelConfiguration(isStoredInMemoryOnly: true))
        var base = ImportDraft(fingerprint: "eligibility")
        base.source = .capture; base.currencyInferred = false; base.automaticSaveAllowed = true; base.extractionSucceeded = true; base.isPurchase = true
        base.amount = "5000"; base.currencyCode = "IDR"; base.date = SpendingDate.canonicalDate(from: .now)
        let mutations: [(inout ImportDraft) -> Void] = [
            { $0.automaticSaveAllowed = false }, { $0.extractionSucceeded = false },
            { $0.isPurchase = false }, { $0.source = .manual }, { $0.automaticSaveAttempted = true },
            { $0.amount = "" }, { $0.date = nil }, { $0.currencyCode = "XYZ" },
            { $0.fingerprint = "" }, { $0.currencyInferred = true }, { $0.amountNeedsReview = true }
        ]
        for (index, mutate) in mutations.enumerated() {
            var draft = base
            draft.fingerprint = "ineligible-\(index)"
            mutate(&draft)
            XCTAssertFalse(ImportExpenseCommit.automaticallyEligible(draft))
            XCTAssertThrowsError(try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: true, automatic: true))
            XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Expense>()), 0)
        }
    }

    @MainActor
    func testDisabledCaptureIsNotUpgradedAndCleanupCanBeRepeated() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ImportStore(directory: directory)
        let data = fixture()
        let id = try await store.receive(data, source: .capture, automaticSaveAllowed: false)
        let repeated = try await store.receive(data, source: .capture, automaticSaveAllowed: true)
        XCTAssertEqual(id, repeated)
        let drafts = try await store.drafts()
        XCTAssertFalse(try XCTUnwrap(drafts.first).automaticSaveAllowed)
        try await store.remove(id)
        try await store.remove(id)
        let remaining = try await store.drafts()
        XCTAssertTrue(remaining.isEmpty)
    }

    func testRupiahGroupingProducesIntegerMinorUnits() {
        XCTAssertEqual(ImportValidation.amount("125.000", profile: .init(code: "IDR", fractionDigits: 0)), 125000)
    }

    func testExplicitCurrencyLabelsAreAcceptedOnlyAtAmountEdges() {
        let idr = CurrencyProfile(code: "IDR", fractionDigits: 0)
        for raw in ["IDR 125.000", "Rp125.000", "Rp. 125.000", "125.000 IDR"] {
            XCTAssertEqual(ImportValidation.amount(raw, profile: idr), 125000)
        }
        for raw in ["Total IDR 125.000", "125IDR000", "USD 125.000"] {
            XCTAssertNil(ImportValidation.amount(raw, profile: idr))
        }
    }

    func testDecimalCurrencyParsesCents() {
        XCTAssertEqual(ImportValidation.amount("12.50", profile: .init(code: "USD", fractionDigits: 2)), 1250)
    }

    func testAmbiguousSeparatorsRequireReview() {
        XCTAssertNil(ImportValidation.amount("1.000", profile: .init(code: "KWD", fractionDigits: 3)))
    }

    func testInvalidAndNegativeAmountsAreRejected() {
        for raw in ["-12", "0", "abc", "12.34.56", "999999999999999999999999999"] {
            XCTAssertNil(ImportValidation.amount(raw, profile: .init(code: "USD", fractionDigits: 2)))
        }
    }

    func testBareDollarSignDoesNotIdentifyUSD() {
        XCTAssertFalse(ImportValidation.hasCurrencyEvidence("USD", in: "Total $12.50"))
        XCTAssertTrue(ImportValidation.hasCurrencyEvidence("USD", in: "Total USD 12.50"))
        XCTAssertTrue(ImportValidation.hasCurrencyEvidence("IDR", in: "Total Rp125.000"))
    }

    func testAmbiguousDateRemainsUnresolved() {
        XCTAssertNil(ImportValidation.date("03/04/2025"))
        XCTAssertNotNil(ImportValidation.date("2025-04-03"))
        XCTAssertNil(ImportValidation.date("2099-04-03"))
    }

    func testUnsupportedCurrencyRequiresManualResolution() {
        XCTAssertNil(ImportValidation.profile("XYZ"))
    }

    func testInvalidImageDoesNotCreateDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ImportStore(directory: directory)
        do { _ = try await store.receive(Data("invalid".utf8)); XCTFail("Expected invalid image") }
        catch { XCTAssertTrue(error is ImportError) }
        let drafts = try await store.drafts()
        XCTAssertTrue(drafts.isEmpty)
    }

    @MainActor
    func testIntakeDeduplicatesAndSurvivesStoreRecreation() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = fixture()
        let store = ImportStore(directory: directory)
        let first = try await store.receive(image)
        let second = try await store.receive(image)
        XCTAssertEqual(first, second)
        let restoredStore = ImportStore(directory: directory)
        var drafts = try await restoredStore.drafts()
        XCTAssertEqual(drafts.count, 1)
        XCTAssertNil(drafts[0].imageData, "Inbox metadata should not decode every screenshot")
        let storedImage = try await restoredStore.image(first)
        XCTAssertEqual(storedImage, image)
        drafts[0].merchant = "Sample Shop"
        drafts[0].amount = "125000"
        try await restoredStore.save(drafts[0])
        let restoredDrafts = try await store.drafts()
        XCTAssertEqual(restoredDrafts.first?.merchant, "Sample Shop")
        try await store.remove(first)
        let empty = try await store.drafts()
        XCTAssertTrue(empty.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: first.uuidString).appending(path: "image").path))
    }

    @MainActor
    func testVisionReadsSyntheticReceipt() async throws {
        let text = try await ScreenshotOCR.recognize(fixture())
        XCTAssertTrue(text.contains("125.000"), text)
        XCTAssertTrue(text.contains("Sample Shop"), text)
    }

    @MainActor
    func testCategoryAndImportFingerprintPersistWithoutChangingAmount() throws {
        let container = try LedgerStore.makeContainer(ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let expense = Expense(amountMinorUnits: 125000, currencyCode: "IDR", currencyFractionDigits: 0)
        XCTAssertEqual(expense.categoryRawValue, "uncategorized")
        expense.categoryRawValue = "transport"
        expense.importFingerprint = "fixture-fingerprint"
        context.insert(expense)
        try context.save()
        let saved = try XCTUnwrap(context.fetch(FetchDescriptor<Expense>()).first)
        XCTAssertEqual(saved.amountMinorUnits, 125000)
        XCTAssertEqual(saved.categoryRawValue, "transport")
        XCTAssertEqual(saved.importFingerprint, "fixture-fingerprint")
        saved.categoryRawValue = "shopping"
        try context.save()
        XCTAssertEqual(saved.amountMinorUnits, 125000)
    }

    @MainActor
    func testLegacyStoreMigratesWithoutRelabelingExpenses() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "legacy.store")
        let id = UUID()
        try autoreleasepool {
            let container = try ModelContainer(for: LegacyExpenseSchema.Expense.self, configurations: ModelConfiguration(url: url))
            let expense = LegacyExpenseSchema.Expense(id: id)
            container.mainContext.insert(expense)
            try container.mainContext.save()
        }
        let container = try LedgerStore.makeContainer(ModelConfiguration(url: url))
        let restored = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Expense>()).first)
        XCTAssertEqual(restored.id, id)
        XCTAssertEqual(restored.categoryRawValue, "food")
        XCTAssertEqual(restored.amountMinorUnits, 4500)
        XCTAssertEqual(restored.note, "Legacy note")
        XCTAssertEqual(restored.importFingerprint, "")
        XCTAssertEqual(restored.kind, .payment)
        XCTAssertNil(restored.minuteOfDay)
        XCTAssertNil(restored.accountID)
        XCTAssertNil(restored.attachment)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Account>()), 0)
    }

    @MainActor
    func testDraftDoesNotEnterLedgerUntilCommittedAndCannotBeCommittedTwice() throws {
        let container = try LedgerStore.makeContainer(ModelConfiguration(isStoredInMemoryOnly: true))
        var draft = ImportDraft(fingerprint: "commit-fixture")
        draft.amount = "125000"
        draft.currencyCode = "IDR"
        draft.date = SpendingDate.canonicalDate(from: .now)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Expense>()), 0)
        try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: false)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Expense>()), 1)
        XCTAssertThrowsError(try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: true))
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Expense>()), 1)
        draft.fingerprint = "different-screenshot"
        XCTAssertThrowsError(try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: false))
        try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: true)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Expense>()), 2)
    }

    @MainActor
    func testMissingDateCannotEnterLedger() throws {
        let container = try LedgerStore.makeContainer(ModelConfiguration(isStoredInMemoryOnly: true))
        var draft = ImportDraft(fingerprint: "missing-date")
        draft.amount = "125000"
        draft.currencyCode = "IDR"
        XCTAssertThrowsError(try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: true))
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Expense>()), 0)
    }

    @MainActor
    func testTotalsNeverCombineRupiahWithDollarMinorUnits() {
        let idr = Expense(amountMinorUnits: 125000, currencyCode: "IDR", currencyFractionDigits: 0)
        let usd = Expense(amountMinorUnits: 1000, currencyCode: "USD", currencyFractionDigits: 2)
        let totals = CurrencySpendingTotals.summarize([idr, usd])
        XCTAssertEqual(totals.count, 2)
        XCTAssertEqual(totals.first { $0.profile.code == "IDR" }?.minorUnits, 125000)
        XCTAssertEqual(totals.first { $0.profile.code == "USD" }?.minorUnits, 1000)
    }

    func testInterruptedIntakeStagingIsCleanedBeforeListing() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let staging = directory.appending(path: ".pending-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try Data("interrupted screenshot".utf8).write(to: staging.appending(path: "image"))
        let drafts = try await ImportStore(directory: directory).drafts()
        XCTAssertTrue(drafts.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
    }

    @MainActor
    func testTodayCanBeCommittedInUTCPlusFourteen() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Pacific/Kiritimati"))
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-01T23:00:00Z"))
        let container = try LedgerStore.makeContainer(ModelConfiguration(isStoredInMemoryOnly: true))
        var draft = ImportDraft(fingerprint: "timezone-fixture")
        draft.amount = "125000"
        draft.currencyCode = "IDR"
        draft.date = SpendingDate.canonicalDate(from: now, calendar: calendar)
        XCTAssertNoThrow(try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: false, now: now, calendar: calendar))
        draft.fingerprint = "future-fixture"
        draft.date = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: draft.date!))
        XCTAssertThrowsError(try ImportExpenseCommit.save(draft, in: container.mainContext, allowSimilar: true, now: now, calendar: calendar))
    }

    func testNormalizedModelAmountsDoNotDependOnSourceSeparators() throws {
        let idr = try XCTUnwrap(ImportValidation.profile("IDR"))
        XCTAssertEqual(ImportValidation.normalizedAmount("790000.00", profile: idr), 790000)
        XCTAssertEqual(ImportValidation.normalizedAmount("512937", profile: idr), 512937)
        XCTAssertNil(ImportValidation.normalizedAmount("790,000.00", profile: idr))
        XCTAssertNil(ImportValidation.normalizedAmount("512937.5", profile: idr))
        XCTAssertNil(ImportValidation.normalizedAmount("-1", profile: idr))
        XCTAssertNil(ImportValidation.normalizedAmount("0", profile: idr))
    }

    func testUnpaidReceiptRetainsSuggestionsAndRetryPreservesEdits() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Requires Foundation Models schema") }
        let fields = ScreenshotFields(amount: "512.937", normalizedAmount: "512937", currency: "IDR",
            merchant: "Sample Restaurant", dateText: "2026-10-28", category: "food", isPurchase: false)
        let draft = ScreenshotExtraction.applying(fields, to: ImportDraft(fingerprint: "synthetic"))
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits(draft.amount, profile: .init(code: "IDR", fractionDigits: 0)), 512937)
        XCTAssertEqual(draft.currencyCode, "IDR")
        XCTAssertEqual(draft.category, "food")
        XCTAssertTrue(draft.message.contains("unpaid"))
        XCTAssertTrue(draft.message.contains("inferred"))
        var edited = draft
        edited.amount = "42"
        edited.merchant = "My merchant"
        edited.category = "shopping"
        let retried = ScreenshotExtraction.applying(fields, to: edited)
        XCTAssertEqual(retried.amount, "42")
        XCTAssertEqual(retried.merchant, "My merchant")
        XCTAssertEqual(retried.category, "shopping")
    }

    @MainActor
    func testPrintedTotalOverridesMisnormalizedAmountAndBlocksAutomaticSave() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Requires Foundation Models schema") }
        let idr = try XCTUnwrap(ImportValidation.profile("IDR"))
        var capture = ImportDraft(fingerprint: "misnormalized")
        capture.source = .capture
        capture.automaticSaveAllowed = true
        capture.recognizedText = "SAMPLE RESTAURANT\n28 Oct 2026\nGrand Total IDR 60.000\nPAID"
        // Reproduces the simulator model's output: correct copied text, wrong normalization.
        let fields = ScreenshotFields(amount: "IDR 60.000", normalizedAmount: "60.00", currency: "IDR",
            merchant: "Sample Restaurant", dateText: "2026-10-28", category: "food", isPurchase: true)
        let draft = ScreenshotExtraction.applying(fields, to: capture)
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits(draft.amount, profile: idr), 60000)
        XCTAssertTrue(draft.amountNeedsReview)
        XCTAssertTrue(draft.message.contains("printed total"), draft.message)
        XCTAssertFalse(ImportExpenseCommit.automaticallyEligible(draft))

        let reloaded = try JSONDecoder().decode(ImportDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertTrue(reloaded.amountNeedsReview)
    }

    @MainActor
    func testMatchingPrintedAndNormalizedAmountsRemainEligible() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Requires Foundation Models schema") }
        let idr = try XCTUnwrap(ImportValidation.profile("IDR"))
        let samples: [(text: String, printed: String, normalized: String, expected: Int64)] = [
            ("Grand Total IDR 60.000\nPAID", "IDR 60.000", "60000", 60000),
            ("Transfer Successful\nIDR 790,000.00", "IDR 790,000.00", "790000.00", 790000),
            ("Grand Total 512.937\nPAID", "512.937", "512937", 512937)
        ]
        for sample in samples {
            var capture = ImportDraft(fingerprint: "matching-\(sample.expected)")
            capture.source = .capture
            capture.automaticSaveAllowed = true
            capture.recognizedText = "IDR\n" + sample.text
            let fields = ScreenshotFields(amount: sample.printed, normalizedAmount: sample.normalized, currency: "IDR",
                merchant: "Sample", dateText: "2026-10-28", category: "food", isPurchase: true)
            let draft = ScreenshotExtraction.applying(fields, to: capture)
            XCTAssertEqual(try CurrencyAmount.parseMinorUnits(draft.amount, profile: idr), sample.expected)
            XCTAssertFalse(draft.amountNeedsReview, sample.printed)
            XCTAssertFalse(draft.message.contains("printed total"), draft.message)
            XCTAssertTrue(ImportExpenseCommit.automaticallyEligible(draft), sample.printed)
        }
    }

    @MainActor
    func testRejectedImageFallsBackToRecognizedTextOnce() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires image API errors") }
        let expected = ScreenshotFields(amount: "125.000", normalizedAmount: "125000", currency: "IDR",
            merchant: "Sample", dateText: "2026-10-28", category: "food", isPurchase: true)
        var imageCalls = 0
        var textCalls = 0
        let result = try await ScreenshotExtraction.imageOrText(hasText: true) {
            imageCalls += 1
            throw LanguageModelError.guardrailViolation(.init(debugDescription: "synthetic image rejection"))
        } text: {
            textCalls += 1
            return expected
        }
        XCTAssertEqual(imageCalls, 1)
        XCTAssertEqual(textCalls, 1)
        XCTAssertTrue(result.usedTextFallback)
        let draft = ScreenshotExtraction.applying(result.fields, to: ImportDraft(fingerprint: "synthetic"))
        XCTAssertEqual(try CurrencyAmount.parseMinorUnits(draft.amount, profile: .init(code: "IDR", fractionDigits: 0)), 125000)
        XCTAssertEqual(draft.category, "food")
    }

    @MainActor
    func testTextModelRejectionStopsAndDoesNotExposeDebugContents() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires image API errors") }
        let rejection = LanguageModelError.guardrailViolation(.init(debugDescription: "private debug contents"))
        var textCalls = 0
        do {
            _ = try await ScreenshotExtraction.imageOrText(hasText: true) { throw rejection } text: {
                textCalls += 1
                throw rejection
            }
            XCTFail("Both models declined; no suggestion should be returned")
        } catch {
            let message = ScreenshotExtraction.failureMessage(for: error)
            XCTAssertTrue(message.contains("declined"))
            XCTAssertFalse(message.contains("private debug contents"))
        }
        XCTAssertEqual(textCalls, 1)
    }

    @MainActor
    func testMissingOCRAndRateLimitsDoNotTriggerAnotherModelRequest() async throws {
        guard #available(iOS 27, *) else { throw XCTSkip("Requires image API errors") }
        let errors: [(Bool, LanguageModelError)] = [
            (false, .guardrailViolation(.init(debugDescription: "synthetic"))),
            (true, .rateLimited(.init(resetDate: nil, debugDescription: "synthetic")))
        ]
        var textCalls = 0
        for (hasText, failure) in errors {
            do {
                _ = try await ScreenshotExtraction.imageOrText(hasText: hasText) { throw failure } text: {
                    textCalls += 1
                    throw failure
                }
                XCTFail("Should preserve the failure")
            } catch { }
        }
        XCTAssertEqual(textCalls, 0)
    }

    @MainActor
    func testLiveImageExtractionOnDevice() async throws {
        guard #available(iOS 27, *), SystemLanguageModel.default.isAvailable else {
            throw XCTSkip("Requires iOS 27 on-device image model")
        }
        let cases: [(text: String, amount: Int64, category: String)] = [
            ("SAMPLE RESTAURANT\n28 Oct 2026\nNoodles       50.000\nTea           10.000\nGrand Total   IDR 60.000\nPAID", 60000, "food"),
            ("Transfer Successful\n28 Oct 2026\nIDR 790,000.00\nBeneficiary: SAMPLE RESTAURANT\nTransfer to bank account\nRemarks: Dinner payment", 790000, "food"),
            ("SAMPLE RESTAURANT - DENPASAR BALI\n28 Oct 2026\nNoodles       435.800\nService       30.506\nTax           46.631\nGrand Total   512.937\nNOT PAID", 512937, "food"),
            ("Transfer Berhasil\n28 Okt 2026\nIDR 3,356,814.00\nNama Penerima: SAMPLE AUTO SERVICE\nJenis Transaksi: Transfer ke rekening\nBerita: Pelunasan servis kopling mobil", 3356814, "transport")
        ]
        for sample in cases {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 800)).pngData { context in
                UIColor.white.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1000, height: 800))
                (sample.text as NSString).draw(
                    in: CGRect(x: 40, y: 40, width: 920, height: 720),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 44), .foregroundColor: UIColor.black])
            }
            let draft = try await ScreenshotExtraction.extract(ImportDraft(fingerprint: "image-model-test", imageData: image))
            XCTAssertEqual(try? CurrencyAmount.parseMinorUnits(draft.amount, profile: .init(code: "IDR", fractionDigits: 0)), sample.amount, draft.message)
            XCTAssertEqual(draft.currencyCode, "IDR", draft.message)
            XCTAssertEqual(draft.category, sample.category, draft.message)
            XCTAssertEqual(draft.date, ImportValidation.date("2026-10-28"), draft.message)
            if sample.text.contains("NOT PAID") { XCTAssertTrue(draft.message.contains("unpaid"), draft.message) }
        }
    }

    @MainActor
    func testLiveStructuredModelWhenRuntimeSupportsIt() async throws {
        guard #available(iOS 26, *), SystemLanguageModel.default.isAvailable else {
            throw XCTSkip("The on-device model is unavailable in this runtime.")
        }
        do {
            let session = LanguageModelSession(instructions: "Extract the completed purchase fields. Copy the source amount, currency, merchant, and date exactly. Category should be shopping.")
            let fields = try await session.respond(to: "Sample Shop\nTotal IDR 125.000\n2025-04-03\nPayment completed", generating: ScreenshotFields.self).content
            XCTAssertEqual(ImportValidation.amount(fields.amount, profile: .init(code: "IDR", fractionDigits: 0)), 125000)
            XCTAssertEqual(fields.currency, "IDR")
            XCTAssertTrue(fields.isPurchase)
        } catch LanguageModelSession.GenerationError.assetsUnavailable {
            throw XCTSkip("The runtime reports model availability but the generation assets are unavailable.")
        } catch LanguageModelSession.GenerationError.unsupportedLanguageOrLocale {
            throw XCTSkip("This runtime does not support the test language/locale.")
        }
    }

    @MainActor
    private func fixture() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 500)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 500))
            ("Sample Shop\nTotal IDR 125.000\n2025-04-03\nPayment completed" as NSString).draw(
                in: CGRect(x: 40, y: 40, width: 900, height: 420),
                withAttributes: [.font: UIFont.systemFont(ofSize: 44), .foregroundColor: UIColor.black])
        }
    }
}

private enum LegacyExpenseSchema {
    @Model final class Expense {
        @Attribute(.unique) var id: UUID
        var amountMinorUnits: Int64
        var currencyCode: String
        var currencyFractionDigits: Int
        var categoryRawValue: String
        var occurredAt: Date
        var note: String
        var createdAt: Date
        init(id: UUID) {
            self.id = id
            amountMinorUnits = 4500
            currencyCode = "USD"
            currencyFractionDigits = 2
            categoryRawValue = "food"
            occurredAt = .now
            note = "Legacy note"
            createdAt = .now
        }
    }
}
