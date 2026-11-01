import Network
import UIKit
import XCTest

@MainActor
final class MoneyFinderUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-appCurrencyCode", "USD", "-appCurrencyFractionDigits", "2"]
        app.launchEnvironment["MONEYFINDER_UI_SESSION"] = UUID().uuidString
    }

    func testOnboardingSkipResumeAndNewCaptureVerification() {
        app.launchArguments += ["-testOnboarding"]
        openReceipt(reference: "onboarding", onboarding: true)
        XCTAssertTrue(app.staticTexts["Track spending with a tap"].waitForExistence(timeout: 5))
        capture("Onboarding welcome")
        app.buttons["captureSetupNext"].tap()
        app.buttons["skipCaptureSetup"].tap()
        XCTAssertTrue(app.navigationBars["Review Import"].waitForExistence(timeout: 15), app.debugDescription)
        verifyOCR()
        app.buttons["closeImport"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
        app.buttons["dashboardCaptureSetup"].tap()
        XCTAssertTrue(app.staticTexts["Choose how captures are saved"].waitForExistence(timeout: 5))
        app.buttons["captureSetupNext"].tap()
        app.buttons["captureSetupNext"].tap()
        app.buttons["captureSetupNext"].tap()
        XCTAssertTrue(app.staticTexts["Try your first capture"].exists)
        app.buttons["checkTestCapture"].tap()
        XCTAssertFalse(app.staticTexts["captureTestReceived"].exists, "An old intake must not verify the test")
        app.terminate()
        app.launch() // A new App Intent delivery occurs after the saved test-start timestamp.
        XCTAssertTrue(app.navigationBars["Review Import"].waitForExistence(timeout: 15), app.debugDescription)
        verifyOCR()
        app.buttons["closeImport"].tap()
        app.buttons["dashboardCaptureSetup"].tap()
        XCTAssertTrue(app.staticTexts["captureTestReceived"].waitForExistence(timeout: 5), app.debugDescription)
        capture("New capture verified in setup")
        app.buttons["captureSetupNext"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dashboardCaptureSetup"].exists)
        XCTAssertTrue(app.buttons["addMenu"].isHittable)
        capture("Verified capture onboarding")
    }

    func testAutomaticCaptureUndoReturnsToPendingReviewWithoutResaving() {
        app.launchArguments += ["-captureAutoSaveEnabled", "YES"]
        openReceipt(reference: "automatic-undo", automatic: true)
        app.alerts["Added to Insights"].buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Automatic save undone")).firstMatch.waitForExistence(timeout: 10))
        app.buttons["closeImport"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "MONEYFINDER_UI_IMAGE")
        app.launch()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "0 entries")).firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        let pending = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pendingCapture.")).firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        pending.tap()
        XCTAssertTrue(app.buttons["saveImport"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts["Added to Insights"].exists)
        app.buttons["closeImport"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
        capture("Automatic capture undone")
    }

    func testAutomaticCaptureEditReturnsToDashboard() {
        app.launchArguments += ["-captureAutoSaveEnabled", "YES"]
        openReceipt(reference: "automatic-edit", automatic: true)
        app.alerts["Added to Insights"].buttons["Edit"].tap()
        XCTAssertTrue(app.navigationBars["Edit Spending"].waitForExistence(timeout: 5))
        enter("expenseNote", "Edited automatic capture")
        app.buttons["saveExpense"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 10), app.debugDescription)
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "expenseRow.")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        XCTAssertEqual(app.textFields["expenseNote"].value as? String, "Edited automatic capture")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pendingCapture.")).firstMatch.exists)
        capture("Automatic capture edited")
    }

    func testDotGroupedRupiahIsNeverSavedAsSmallerAmount() {
        app.launchArguments += ["-captureAutoSaveEnabled", "YES"]
        launchReceipt(reference: "dot-grouped", total: "IDR 125.000")
        let added = app.alerts["Added to Insights"]
        let amount = app.textFields["importAmount"]
        func amountFilled() -> Bool {
            guard amount.exists, let value = amount.value as? String else { return false }
            return !value.isEmpty && value != amount.placeholderValue
        }
        let deadline = Date.now.addingTimeInterval(60)
        while Date.now < deadline, !added.exists, !amountFilled() {
            RunLoop.current.run(until: .now.addingTimeInterval(0.5))
        }
        // Automatic saving, when eligible, starts right after extraction fills the draft.
        _ = added.waitForExistence(timeout: 5)
        capture("Dot-grouped rupiah result")
        if added.exists {
            XCTAssertTrue(added.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "125,000")).firstMatch.exists, app.debugDescription)
        } else {
            XCTAssertEqual(amount.value as? String, "125000", app.debugDescription)
        }
    }

    /// Runs the whole fallback against a local server: the iPhone has no Apple Intelligence, the user adds
    /// a service in Settings, and the next capture is read by it and saved under the usual rules.
    func testAddedAIServiceReadsCapturesWithoutAppleIntelligence() throws {
        let server = try SyntheticAIServer()
        defer { server.stop() }
        app.launchArguments += ["-SimulateNoAppleIntelligence", "YES", "-captureAutoSaveEnabled", "YES"]
        app.launch()
        addCustomService(server)
        capture("AI service added")
        launchReceipt(reference: "cloud", total: "IDR 125.000")
        let added = app.alerts["Added to Insights"]
        XCTAssertTrue(added.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(added.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "125,000")).firstMatch.exists, app.debugDescription)
        capture("Capture read by AI service")
        XCTAssertEqual(server.paths, ["GET /v1/models", "POST /v1/chat/completions"])
    }

    func testReadingWithAnAIServiceCanBeStopped() throws {
        let server = try SyntheticAIServer(answersCompletions: false)
        defer { server.stop() }
        app.launchArguments += ["-SimulateNoAppleIntelligence", "YES", "-captureAutoSaveEnabled", "YES"]
        app.launch()
        addCustomService(server)
        launchReceipt(reference: "cloud-stop", total: "IDR 125.000")
        let stop = app.buttons["stopExtraction"]
        XCTAssertTrue(stop.waitForExistence(timeout: 20), app.debugDescription)
        capture("Reading with AI service")
        stop.tap()
        let stopped = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Stopped reading")).firstMatch
        XCTAssertTrue(stopped.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["closeImport"].isEnabled)
        XCTAssertFalse(app.alerts["Added to Insights"].exists)
    }

    private func addCustomService(_ server: SyntheticAIServer) {
        app.buttons["showSettings"].tap()
        let link = app.buttons["aiServices"]
        XCTAssertTrue(link.waitForExistence(timeout: 5), app.debugDescription)
        link.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Text recognition only")).firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["addAIService"].tap()
        XCTAssertTrue(app.buttons["aiServiceProvider"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["aiServiceProvider"].tap()
        app.buttons["OpenAI-Compatible Server"].tap()
        let address = app.textFields["aiServiceServer"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        address.tap()
        address.typeText(server.address)
        let check = app.buttons["checkAIService"]
        reveal(check)
        check.tap()
        let model = NSPredicate(format: "value == %@", "synthetic-model")
        expectation(for: model, evaluatedWith: app.textFields["aiServiceModel"])
        waitForExpectations(timeout: 15)
        capture("AI service checked")
        app.buttons["saveAIService"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Custom Server · synthetic-model")).firstMatch.waitForExistence(timeout: 5), app.debugDescription)
    }

    private func openManualEntry() {
        app.buttons["addMenu"].tap()
        app.buttons["addManualSpending"].tap()
    }

    func testManualSaveUndoEditPersistenceAndDelete() {
        app.launch()
        app.buttons["addMenu"].tap()
        app.buttons["Manual spending"].tap()
        XCTAssertFalse(app.buttons["saveExpense"].isEnabled)
        choose("expenseCategory", "Groceries")
        enter("amountField", "1234")
        app.buttons["keyboardSaveExpense"].tap()
        XCTAssertTrue(app.buttons["undoSave"].waitForExistence(timeout: 5))
        app.buttons["undoSave"].tap()
        XCTAssertTrue(app.buttons["expenseCategory"].label.contains("Groceries"), app.debugDescription)
        XCTAssertEqual(app.textFields["amountField"].value as? String, "1,234")
        app.buttons["saveExpense"].tap()
        app.buttons["manualDone"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Groceries")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        choose("expenseCategory", "Health")
        enter("expenseNote", "Pharmacy")
        app.buttons["saveExpense"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Health")).firstMatch.waitForExistence(timeout: 5))
        capture("Manual entry edited")
        XCTAssertFalse(app.buttons["Next week"].isEnabled)
        app.buttons["Previous week"].tap()
        XCTAssertTrue(app.staticTexts["No Spending"].waitForExistence(timeout: 5))
        app.buttons["Next week"].tap()
        app.buttons["Month"].tap()
        XCTAssertFalse(app.buttons["Next month"].isEnabled)
        app.buttons["Previous month"].tap()
        XCTAssertTrue(app.staticTexts["No Spending"].waitForExistence(timeout: 5))
        app.buttons["Next month"].tap()
        app.terminate()
        app.launch()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Health")).firstMatch.tap()
        XCTAssertEqual(app.textFields["expenseNote"].value as? String, "Pharmacy")
        app.buttons["deleteExpense"].tap()
        app.sheets.buttons["Delete Spending"].tap()
        XCTAssertTrue(app.staticTexts["No Spending"].waitForExistence(timeout: 5))
    }

    func testIntentOCRReviewSaveAndExactDuplicateProtection() {
        app.launch()
        openManualEntry()
        enter("amountField", "10")
        app.buttons["keyboardSaveExpense"].tap()
        app.buttons["manualDone"].tap()
        openReceipt(reference: "A")
        completeImport()
        app.buttons["saveImport"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "125,000", "10.00")).firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        capture("Separate IDR and USD totals")
        openReceipt(reference: "A")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "already been saved")).firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["saveImport"].isEnabled)
        app.buttons["closeImport"].tap()
    }

    func testDraftSurvivesRelaunchAndCanBeDiscarded() {
        openReceipt(reference: "draft")
        enter("importMerchant", "Kept Draft")
        choose("importCurrency", "IDR")
        app.buttons["retryExtraction"].tap()
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["retryExtraction"])
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 45), .completed, app.debugDescription)
        XCTAssertEqual(app.textFields["importMerchant"].value as? String, "Kept Draft")
        app.buttons["closeImport"].tap()
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "MONEYFINDER_UI_IMAGE")
        app.launch()
        app.buttons["Review screenshots"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Kept Draft")).firstMatch.tap()
        XCTAssertEqual(app.textFields["importMerchant"].value as? String, "Kept Draft")
        capture("Recovered draft")
        app.swipeUp()
        app.buttons["Discard Import"].tap()
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.staticTexts["No screenshots waiting for review."].waitForExistence(timeout: 5))
    }

    func testSimilarPurchaseRequiresExplicitOverride() {
        openReceipt(reference: "first")
        completeImport()
        app.buttons["saveImport"].tap()
        openReceipt(reference: "second")
        completeImport()
        XCTAssertFalse(app.buttons["saveImport"].isEnabled)
        app.swipeUp()
        let labeledToggle = app.switches["Save as a separate expense"]
        XCTAssertTrue(labeledToggle.waitForExistence(timeout: 5), app.debugDescription)
        let toggle = labeledToggle.switches.firstMatch.exists ? labeledToggle.switches.firstMatch : labeledToggle
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(app.buttons["saveImport"].isEnabled, app.debugDescription)
        capture("Potential duplicate warning")
        app.buttons["saveImport"].tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: 5))
    }

    func testAddCaptureShortcutInstallsReadyMadeWorkflow() {
        app.launchArguments += ["-captureSetupStep", "2"]
        app.launch()
        app.buttons["dashboardCaptureSetup"].tap()
        capture("Add Capture Shortcut setup button")
        app.buttons["addCaptureShortcut"].tap()
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        XCTAssertTrue(shortcuts.wait(for: .runningForeground, timeout: 20), app.debugDescription)
        let add = shortcuts.buttons["Add Shortcut"]
        XCTAssertTrue(add.waitForExistence(timeout: 30), shortcuts.debugDescription)
        let attachment = XCTAttachment(screenshot: shortcuts.screenshot())
        attachment.name = "Ready-made Capture Spending installation"
        attachment.lifetime = .keepAlways
        self.add(attachment)
        add.tap()
        let replace = shortcuts.alerts.buttons["Replace Shortcut"]
        if replace.waitForExistence(timeout: 2) { replace.tap() }
        print("INSTALLED_CAPTURE_SHORTCUT\n" + shortcuts.debugDescription)
        XCTAssertTrue(shortcuts.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Capture Spending")).firstMatch.waitForExistence(timeout: 15), shortcuts.debugDescription)
        app.activate()
        XCTAssertTrue(app.navigationBars["Capture Finder Setup"].waitForExistence(timeout: 5))
    }

    func testBackTapInstructionsAndPhotoPickerImport() throws {
        app.launch()
        app.launchArguments += ["-captureSetupStep", "2"]
        app.terminate()
        app.launch()
        app.buttons["dashboardCaptureSetup"].tap()
        XCTAssertTrue(app.buttons["addCaptureShortcut"].waitForExistence(timeout: 5))
        capture("Back Tap setup")
        app.buttons["skipCaptureSetup"].tap()
        app.buttons["addMenu"].tap()
        app.buttons["importScreenshotAction"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 10), app.debugDescription)
        capture("System photo picker")
        app.buttons["Cancel"].tap()
        guard ProcessInfo.processInfo.environment["MONEYFINDER_SEEDED_PHOTOS"] == "1" else {
            throw XCTSkip("Selecting a Photos image requires an explicitly seeded synthetic photo library.")
        }
        app.buttons["addMenu"].tap()
        app.buttons["importScreenshotAction"].tap()
        let receipt = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 5), "Seed the simulator with the synthetic receipt before running this test.")
        receipt.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Review Import"].waitForExistence(timeout: 10))
        verifyOCR()
        capture("Screenshot selected from Photos")
    }

    func testReminderSettingsCanBeEnabledAndDisabled() {
        app.launch()
        app.buttons["showSettings"].tap()
        let labeledToggle = app.switches["dailyReminderToggle"]
        XCTAssertTrue(labeledToggle.waitForExistence(timeout: 5))
        let toggle = labeledToggle.switches.firstMatch.exists ? labeledToggle.switches.firstMatch : labeledToggle
        let initial = toggle.value as? String
        if initial == "1" { toggle.tap() }
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.tap()
        let appAllow = app.alerts.buttons["Allow"]
        let systemAllow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if appAllow.waitForExistence(timeout: 2) { appAllow.tap() }
        else if systemAllow.waitForExistence(timeout: 2) { systemAllow.tap() }
        let enabled = NSPredicate(format: "value == %@ AND enabled == true", "1")
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: toggle)], timeout: 10)
        capture("Reminder state after permission request")
        XCTAssertEqual(result, .completed, app.debugDescription)
        capture("Daily reminder enabled")
        toggle.tap()
        let disabled = NSPredicate(format: "value == %@ AND enabled == true", "0")
        expectation(for: disabled, evaluatedWith: toggle)
        waitForExpectations(timeout: 5)
        if initial == "1" { toggle.tap() }
        app.buttons["Done"].tap()
    }

    private func launchReceipt(reference: String, total: String) {
        app.terminate()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        let receiptDay = formatter.string(from: .now)
        let data = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 500)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 500))
            ("Sample Shop\nTotal \(total)\n\(receiptDay)\nPayment completed\nReference \(reference)" as NSString).draw(in: CGRect(x: 40, y: 40, width: 900, height: 420), withAttributes: [.font: UIFont.systemFont(ofSize: 44), .foregroundColor: UIColor.black])
        }
        app.launchEnvironment["MONEYFINDER_UI_IMAGE"] = data.base64EncodedString()
        app.launch()
    }

    /// Automatic-save flows use an ungrouped total so they don't depend on how the model normalizes
    /// dot-grouped rupiah (testDotGroupedRupiahIsNeverSavedAsSmallerAmount covers that case). Comma
    /// grouping is avoided too: the iOS 27.2 simulator's OCR reads "IDR 125,000" as "DR 125,000",
    /// which correctly sends the capture to review as an inferred currency.
    private func openReceipt(reference: String, automatic: Bool = false, onboarding: Bool = false) {
        launchReceipt(reference: reference, total: automatic ? "IDR 125000" : "IDR 125.000")
        if onboarding {
            XCTAssertTrue(app.navigationBars["Capture Finder Setup"].waitForExistence(timeout: 15), app.debugDescription)
            return
        }
        if automatic {
            let added = app.alerts["Added to Insights"]
            XCTAssertTrue(added.waitForExistence(timeout: 45), app.debugDescription)
            capture("Automatic Added confirmation")
            XCTAssertTrue(added.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "125,000")).firstMatch.exists,
                          "The automatic save must keep the full rupiah amount. \(app.debugDescription)")
            return
        }
        XCTAssertTrue(app.navigationBars["Review Import"].waitForExistence(timeout: 15), app.debugDescription)
        verifyOCR()
        capture("OCR receipt review")
    }

    private func verifyOCR() {
        let status = app.staticTexts["extractionStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), app.debugDescription)
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "ready"), object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 45), .completed, app.debugDescription)
        let recognized = app.buttons["recognizedText"]
        reveal(recognized)
        recognized.tap()
        let text = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "125.000")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5), app.debugDescription)
        capture("Actual OCR text")
        app.swipeDown()
        app.swipeDown()
    }

    private func completeImport() {
        enter("importAmount", "125000")
        choose("importCurrency", "IDR")
        if app.buttons["chooseImportDate"].exists { app.buttons["chooseImportDate"].tap() }
        choose("importCategory", "Transport")
    }
    private func enter(_ identifier: String, _ text: String) {
        let field = app.textFields[identifier]
        reveal(field)
        field.tap()
        if let existing = field.value as? String, existing != field.placeholderValue, !existing.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
        }
        field.typeText(text)
        if identifier.hasPrefix("import"), app.buttons["importKeyboardDone"].exists {
            app.buttons["importKeyboardDone"].tap()
        }
    }
    private func choose(_ identifier: String, _ label: String) {
        let picker = app.buttons[identifier]
        reveal(picker)
        picker.tap()
        app.buttons[label].tap()
    }
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return }
            if element.exists && element.frame.maxY < 140 { app.swipeDown() }
            else { app.swipeUp() }
        }
        XCTAssertTrue(element.exists && element.isHittable, app.debugDescription)
    }
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

/// A minimal OpenAI-compatible server inside the test runner, so no capture leaves the simulator.
private final class SyntheticAIServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "SyntheticAIServer")
    private let answersCompletions: Bool
    private var received: [String] = []
    var paths: [String] { queue.sync { received } }
    var address: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)/v1" }

    init(answersCompletions: Bool = true) throws {
        self.answersCompletions = answersCompletions
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            self.receive(on: connection, buffer: Data())
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success else { throw URLError(.cannotConnectToHost) }
    }
    func stop() { listener.cancel() }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, finished, error in
            guard let self, error == nil else { return }
            let buffer = buffer + (data ?? Data())
            guard let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if !finished { self.receive(on: connection, buffer: buffer) }
                return
            }
            let lines = String(decoding: buffer[..<headerEnd.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let length = lines.first { $0.lowercased().hasPrefix("content-length:") }
                .flatMap { Int($0.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) } ?? 0
            guard buffer.count - headerEnd.upperBound >= length else {
                if !finished { self.receive(on: connection, buffer: buffer) }
                return
            }
            let path = lines[0].split(separator: " ").prefix(2).joined(separator: " ")
            self.received.append(path)
            if path.hasSuffix("/models") {
                self.reply(["data": [["id": "synthetic-model"]]], on: connection)
            } else if self.answersCompletions {
                let today = Date.now.formatted(.iso8601.year().month().day())
                let fields = "{\"amount\":\"IDR 125.000\",\"normalizedAmount\":\"125000\",\"currency\":\"IDR\",\"merchant\":\"Sample Shop\",\"dateText\":\"\(today)\",\"category\":\"shopping\",\"isPurchase\":true}"
                self.reply(["choices": [["finish_reason": "stop", "message": ["role": "assistant", "content": fields]]]], on: connection)
            }
        }
    }
    private func reply(_ body: [String: Any], on connection: NWConnection) {
        let data = (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
        let head = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in connection.cancel() })
    }
}
