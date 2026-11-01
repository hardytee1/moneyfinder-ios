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

    func testManualSaveUndoEditPersistenceAndDelete() {
        app.launch()
        XCTAssertFalse(app.buttons["saveExpense"].isEnabled)
        choose("expenseCategory", "Groceries")
        enter("amountField", "1234")
        app.buttons["keyboardSaveExpense"].tap()
        XCTAssertTrue(app.buttons["undoSave"].waitForExistence(timeout: 5))
        app.buttons["undoSave"].tap()
        XCTAssertTrue(app.buttons["expenseCategory"].label.contains("Groceries"), app.debugDescription)
        XCTAssertEqual(app.textFields["amountField"].value as? String, "1,234")
        app.buttons["saveExpense"].tap()
        app.buttons["showInsights"].tap()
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
        app.buttons["showInsights"].tap()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Health")).firstMatch.tap()
        XCTAssertEqual(app.textFields["expenseNote"].value as? String, "Pharmacy")
        app.buttons["deleteExpense"].tap()
        app.sheets.buttons["Delete Spending"].tap()
        XCTAssertTrue(app.staticTexts["No Spending"].waitForExistence(timeout: 5))
    }

    func testIntentOCRReviewSaveAndExactDuplicateProtection() {
        app.launch()
        enter("amountField", "10")
        app.buttons["keyboardSaveExpense"].tap()
        openReceipt(reference: "A")
        completeImport()
        app.buttons["saveImport"].tap()
        XCTAssertTrue(app.buttons["showInsights"].waitForExistence(timeout: 5))
        app.buttons["showInsights"].tap()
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
        app.buttons["Imports"].tap()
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
        XCTAssertTrue(app.buttons["showInsights"].waitForExistence(timeout: 5))
    }

    func testAddCaptureShortcutInstallsReadyMadeWorkflow() {
        app.launch()
        enter("amountField", "42")
        app.buttons["keyboardDone"].tap()
        capture("Add Capture Shortcut home button")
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
        XCTAssertEqual(app.textFields["amountField"].value as? String, "42")
    }

    func testBackTapInstructionsAndPhotoPickerImport() {
        app.launch()
        app.buttons["Imports"].tap()
        app.buttons["Set up Back Tap"].tap()
        XCTAssertTrue(app.buttons["addCaptureShortcut"].waitForExistence(timeout: 5))
        capture("Back Tap setup")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Import Screenshot"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 10), app.debugDescription)
        capture("System photo picker")
        app.buttons["Cancel"].tap()
        app.buttons["Import Screenshot"].tap()
        let receipt = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 5), "Seed the simulator with the synthetic receipt before running this test.")
        receipt.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Review Import"].waitForExistence(timeout: 10))
        verifyOCR()
        capture("Screenshot selected from Photos")
    }

    func testReminderSettingsCanBeEnabledAndDisabled() {
        app.launch()
        app.buttons["showInsights"].tap()
        app.buttons["showSettings"].tap()
        let labeledToggle = app.switches.firstMatch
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

    private func openReceipt(reference: String) {
        app.terminate()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        let receiptDay = formatter.string(from: .now)
        let data = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 500)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 500))
            ("Sample Shop\nTotal IDR 125.000\n\(receiptDay)\nPayment completed\nReference \(reference)" as NSString).draw(in: CGRect(x: 40, y: 40, width: 900, height: 420), withAttributes: [.font: UIFont.systemFont(ofSize: 44), .foregroundColor: UIColor.black])
        }
        app.launchEnvironment["MONEYFINDER_UI_IMAGE"] = data.base64EncodedString()
        app.launch()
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
