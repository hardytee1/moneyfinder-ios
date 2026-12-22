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
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["dashboardCaptureSetup"].exists)
        XCTAssertTrue(app.buttons["addMenu"].isHittable)
        capture("Verified capture onboarding")
    }

    func testAutomaticCaptureUndoReturnsToPendingReviewWithoutResaving() {
        app.launchArguments += ["-captureAutoSaveEnabled", "YES"]
        openReceipt(reference: "automatic-undo", automatic: true)
        app.alerts["Added to Transactions"].buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Automatic save undone")).firstMatch.waitForExistence(timeout: 10))
        app.buttons["closeImport"].tap()
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "MONEYFINDER_UI_IMAGE")
        app.launch()
        openTab("Transactions")
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: 5), app.debugDescription)
        openTab("Dashboard")
        let pending = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pendingCapture.")).firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout: 5))
        pending.tap()
        XCTAssertTrue(app.buttons["saveImport"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts["Added to Transactions"].exists)
        app.buttons["closeImport"].tap()
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 5))
        capture("Automatic capture undone")
    }

    func testAutomaticCaptureEditReturnsToDashboard() {
        app.launchArguments += ["-captureAutoSaveEnabled", "YES"]
        openReceipt(reference: "automatic-edit", automatic: true)
        app.alerts["Added to Transactions"].buttons["Edit"].tap()
        XCTAssertTrue(app.navigationBars["Edit Transaction"].waitForExistence(timeout: 5))
        enter("expenseNote", "Edited automatic capture")
        app.buttons["saveExpense"].tap()
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pendingCapture.")).firstMatch.exists)
        openTab("Transactions")
        assertLabel(of: row(containing: "Edited automatic capture"), contains: "Has image")
        row(containing: "Edited automatic capture").tap()
        XCTAssertEqual(field("expenseNote").value as? String, "Edited automatic capture")
        app.buttons["cancelExpense"].tap()
        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 5))
        capture("Automatic capture edited")
    }

    func testDotGroupedRupiahIsNeverSavedAsSmallerAmount() {
        app.launchArguments += ["-captureAutoSaveEnabled", "YES"]
        launchReceipt(reference: "dot-grouped", total: "IDR 125.000")
        let added = app.alerts["Added to Transactions"]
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
        let added = app.alerts["Added to Transactions"]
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
        XCTAssertFalse(app.alerts["Added to Transactions"].exists)
    }

    private func addCustomService(_ server: SyntheticAIServer) {
        openTab("Settings")
        let link = app.buttons["aiServices"]
        reveal(link)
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

    func testManualEntryEditPersistenceAndDelete() {
        app.launch()
        openManualEntry()
        XCTAssertTrue(app.navigationBars["New Transaction"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["saveExpense"].isEnabled)
        enter("amountField", "1234")
        XCTAssertEqual(field("amountField").value as? String, "1,234")
        // The form used to repeat these in the keyboard toolbar.
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Save")).count, 1)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Cancel")).count, 1)
        XCTAssertFalse(app.buttons["Done"].exists)
        choose("expenseCategory", "Groceries")
        enter("expenseNote", "Weekly shop")
        reveal(app.buttons["addAttachment"])
        capture("New transaction form")
        app.buttons["saveExpense"].tap()
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 5))
        openTab("Transactions")
        let saved = row(containing: "Groceries")
        XCTAssertTrue(saved.label.contains("Weekly shop"), saved.label)
        saved.tap()
        choose("expenseCategory", "Health")
        enter("expenseNote", "Pharmacy")
        app.buttons["saveExpense"].tap()
        _ = row(containing: "Health")
        capture("Manual entry edited")
        XCTAssertFalse(app.buttons["Next month"].isEnabled)
        app.buttons["Previous month"].tap()
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: 5))
        app.buttons["Next month"].tap()
        app.terminate()
        app.launch()
        openTab("Transactions")
        row(containing: "Health").tap()
        XCTAssertEqual(field("expenseNote").value as? String, "Pharmacy")
        reveal(app.buttons["deleteExpense"])
        app.buttons["deleteExpense"].tap()
        confirm("Delete Transaction")
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: 5))
    }

    func testTransactionsAreFoundBySearching() {
        app.launch()
        for (amount, note) in [("15", "Pharmacy"), ("30", "Weekly shop")] {
            openManualEntry()
            enter("amountField", amount)
            enter("expenseNote", note)
            app.buttons["saveExpense"].tap()
            _ = row(containing: note)
        }
        openTab("Transactions")
        app.buttons["Previous month"].tap()
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: 5), app.debugDescription)

        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("weekly")
        _ = row(containing: "Weekly shop")
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(app.staticTexts["All dates"].exists, "A search covers every month")
        assertLabel(of: field("visibleSpent"), contains: "30.00")
        capture("Transactions found by note")

        search.typeText(" 15")
        XCTAssertTrue(app.staticTexts["No Results for “weekly 15”"].waitForExistence(timeout: 5), app.debugDescription)
        capture("No search results")
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 9) + "15")
        row(containing: "Pharmacy").tap()
        XCTAssertEqual(field("expenseNote").value as? String, "Pharmacy")
    }

    func testCancelAsksBeforeDiscardingAnUnsavedEntry() {
        app.launch()
        openManualEntry()
        app.buttons["cancelExpense"].tap()
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 5), "An untouched form closes at once")
        openManualEntry()
        enter("amountField", "5")
        app.buttons["cancelExpense"].tap()
        confirm("Discard Changes")
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 5))
        openTab("Transactions")
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: 5))
    }

    func testAccountBalancesFollowTransactionsAndTransfers() {
        app.launch()
        addAccount("Bank", balance: "100")
        addAccount("Wallet", balance: "")
        openManualEntry()
        enter("amountField", "15")
        app.buttons["saveExpense"].tap()
        openManualEntry()
        enter("amountField", "30")
        app.buttons["Transfer"].tap()
        XCTAssertTrue(app.buttons["saveExpense"].isEnabled, "Both accounts are chosen already. \(app.debugDescription)")
        app.buttons["saveExpense"].tap()
        assertLabel(of: app.buttons["accountRow.Bank"], contains: "55.00")
        assertLabel(of: app.buttons["accountRow.Wallet"], contains: "30.00")
        capture("Accounts after a transfer")

        app.buttons["accountRow.Wallet"].tap()
        XCTAssertTrue(app.buttons["clearAccountFilter"].waitForExistence(timeout: 5))
        _ = row(containing: "Bank → Wallet")
        XCTAssertEqual(rows.count, 1)
        app.buttons["clearAccountFilter"].tap()
        XCTAssertTrue(app.staticTexts["visibleSpent"].waitForExistence(timeout: 5) || app.otherElements["visibleSpent"].exists)
        XCTAssertEqual(rows.count, 2)
        app.buttons["Income"].tap()
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: 5))
        app.buttons["Payments"].tap()
        XCTAssertEqual(rows.count, 1)
        capture("Transactions filtered by type")
    }

    func testDashboardShowsThreeMostActiveAccountsUntilExpanded() {
        app.launch()
        for name in ["One", "Two", "Three"] { addAccount(name, balance: "10") }
        XCTAssertFalse(app.buttons["toggleAllAccounts"].exists, "Three accounts all fit")
        let add = app.buttons["addAccount"]
        reveal(add)
        add.tap()
        enter("accountName", "Four")
        app.buttons["saveAccount"].tap()
        let toggle = app.buttons["toggleAllAccounts"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["accountRow.Four"].exists)
        XCTAssertLessThan(field("monthIncome").frame.minY, field("totalBalance").frame.minY)
        capture("Dashboard with accounts hidden")

        reveal(toggle)
        toggle.tap()
        XCTAssertTrue(app.buttons["accountRow.Four"].waitForExistence(timeout: 5), app.debugDescription)
        reveal(toggle)
        toggle.tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["accountRow.Four"])
        waitForExpectations(timeout: 5)
    }

    func testPlanningEmptyStateAddMoreAndEdit() {
        app.launch()
        openTab("Planning")
        XCTAssertTrue(app.buttons["addFirstPlan"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["addFirstBudget"].exists)
        XCTAssertFalse(app.buttons["editPlans"].exists)
        XCTAssertFalse(app.buttons["editBudgets"].exists)
        capture("Empty planning")

        app.buttons["addFirstPlan"].tap()
        enter("planName", "Rent")
        enter("planAmount", "500")
        choose("planReminder", "None")
        app.buttons["savePlan"].tap()
        XCTAssertTrue(app.buttons["planRow.Rent"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["addFirstPlan"].exists)
        app.buttons["addMorePlans"].tap()
        enter("planName", "Gym")
        enter("planAmount", "30")
        choose("planReminder", "None")
        app.buttons["savePlan"].tap()
        XCTAssertTrue(app.buttons["planRow.Gym"].waitForExistence(timeout: 5), app.debugDescription)

        app.buttons["editPlans"].tap()
        XCTAssertTrue(app.buttons["deletePlan.Gym"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["recordPlan.Rent"].exists, "Recording is hidden while editing")
        XCTAssertFalse(app.buttons["addMorePlans"].exists)
        XCTAssertFalse(app.buttons["deleteBudget.Food"].exists)
        capture("Editing planned payments")
        app.buttons["deletePlan.Gym"].tap()
        confirm("Delete Planned Payment")
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.buttons["planRow.Gym"])
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.buttons["planRow.Rent"].exists)
        app.buttons["editPlans"].tap()
        XCTAssertTrue(app.buttons["recordPlan.Rent"].waitForExistence(timeout: 5), app.debugDescription)

        app.buttons["addFirstBudget"].tap()
        enter("budgetName", "Food")
        enter("budgetAmount", "100")
        app.buttons["saveBudget"].tap()
        XCTAssertTrue(app.buttons["budgetRow.Food"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["addMoreBudgets"].exists)
        capture("Planning with a plan and a budget")
        app.buttons["editBudgets"].tap()
        app.buttons["deleteBudget.Food"].tap()
        confirm("Delete Budget")
        XCTAssertTrue(app.buttons["addFirstBudget"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["editBudgets"].exists, "Editing ends with the last budget")
    }

    func testPlannedPaymentIsRecordedAndCountsTowardABudget() {
        app.launch()
        openTab("Planning")
        app.buttons["addPlanningMenu"].tap()
        app.buttons["addBudget"].tap()
        enter("budgetName", "Fun")
        enter("budgetAmount", "50")
        let category = app.buttons["budgetCategory.entertainment"]
        reveal(category)
        category.tap()
        app.buttons["saveBudget"].tap()

        app.buttons["addPlanningMenu"].tap()
        app.buttons["addPlan"].tap()
        enter("planName", "Claude subscription")
        enter("planAmount", "20")
        choose("expenseCategory", "Entertainment")
        app.buttons["savePlan"].tap()
        allowNotificationsIfAsked()
        let plan = app.buttons["planRow.Claude subscription"]
        XCTAssertTrue(plan.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(plan.label.contains("Due today"), plan.label)
        assertLabel(of: app.buttons["budgetRow.Fun"], contains: "$50.00 left")
        capture("Planned payment and budget")

        app.buttons["recordPlan.Claude subscription"].tap()
        confirm("Paid Today")
        assertLabel(of: app.buttons["budgetRow.Fun"], contains: "$30.00 left")
        XCTAssertTrue(plan.exists)
        XCTAssertFalse(plan.label.contains("Due today"), "The plan moves to next month. \(plan.label)")
        openTab("Transactions")
        _ = row(containing: "Claude subscription")
        openTab("Statistics")
        XCTAssertTrue(app.staticTexts["Spending by category"].waitForExistence(timeout: 5) || app.staticTexts["Entertainment"].exists)
        capture("Statistics")
    }

    func testBackupsAreSavedMergedAndDeleted() {
        app.launchArguments += ["-autoBackupEnabled", "YES"]
        app.launch()
        addAccount("Bank", balance: "100")
        openManualEntry()
        enter("amountField", "15")
        app.buttons["saveExpense"].tap()

        // Leaving the app makes the automatic backup that is due.
        openTab("Settings")
        app.buttons["settingsBackup"].tap()
        XCTAssertTrue(app.navigationBars["Backup & Restore"].waitForExistence(timeout: 5), app.debugDescription)
        capture("Backup and restore")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.wait(for: .runningBackgroundSuspended, timeout: 5))
        app.activate()
        let automatic = app.buttons.matching(identifier: "backupFile.automatic").firstMatch
        for _ in 0..<6 where !automatic.exists { app.swipeUp() }
        XCTAssertTrue(automatic.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<6 where !app.buttons["backUpOnDevice"].isHittable { app.swipeDown() }
        app.buttons["backUpOnDevice"].tap()
        dismissAlert("Backup Saved")

        // Merging brings the deleted transaction back, without a second copy of the account.
        openTab("Transactions")
        row(containing: "15.00").tap()
        reveal(app.buttons["deleteExpense"])
        app.buttons["deleteExpense"].tap()
        confirm("Delete Transaction")
        XCTAssertTrue(app.staticTexts["No Transactions"].waitForExistence(timeout: 5), app.debugDescription)
        openTab("Settings", title: "Backup & Restore")
        let manual = app.buttons.matching(identifier: "backupFile.manual").firstMatch
        reveal(manual)
        capture("Saved backups")
        manual.tap()
        let restore = app.alerts["Restore this backup?"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(restore.buttons["Replace Everything"].exists)
        capture("Merge or replace")
        restore.buttons["Merge"].tap()
        dismissAlert("Backup Merged")
        openTab("Dashboard")
        assertLabel(of: app.buttons["accountRow.Bank"], contains: "85.00")
        XCTAssertEqual(app.buttons.matching(identifier: "accountRow.Bank").count, 1)

        openTab("Settings", title: "Backup & Restore")
        reveal(manual)
        manual.swipeLeft()
        app.buttons["Delete"].tap()
        app.alerts["Delete this backup?"].buttons["Delete Backup"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: manual)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed, app.debugDescription)
        XCTAssertTrue(automatic.exists)
    }

    func testCustomCategoryCanBeAddedWhileEnteringATransaction() {
        app.launch()
        openManualEntry()
        enter("amountField", "12")
        app.buttons["newCategory"].tap()
        enter("categoryName", "Pets")
        app.buttons["saveCategory"].tap()
        XCTAssertTrue(app.navigationBars["New Transaction"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["expenseCategory"].value as? String, "Pets", app.debugDescription)
        app.buttons["saveExpense"].tap()
        openTab("Transactions")
        _ = row(containing: "Pets")
    }

    func testIntentOCRReviewSaveAndExactDuplicateProtection() {
        app.launch()
        openManualEntry()
        enter("amountField", "10")
        app.buttons["saveExpense"].tap()
        openReceipt(reference: "A")
        completeImport()
        app.buttons["saveImport"].tap()
        openTab("Transactions")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@ AND label CONTAINS %@", "visibleSpent", "125,000", "10.00")).firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        assertLabel(of: row(containing: "125,000"), contains: "Has image")
        capture("Separate IDR and USD totals")
        openReceipt(reference: "A")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "already been saved")).firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["saveImport"].isEnabled)
        app.buttons["closeImport"].tap()
    }

    func testImportedImageIsEditedInReviewAndInTheViewer() {
        openReceipt(reference: "edit")
        completeImport()
        let screenshot = app.buttons["importImage"]
        reveal(screenshot)
        assertValue(of: screenshot, is: "Landscape")
        // Review Import rotates and crops without an Edit step.
        app.buttons["rotateImportImage"].tap()
        assertValue(of: screenshot, is: "Portrait")
        app.buttons["resetImportImage"].tap()
        assertValue(of: screenshot, is: "Landscape")
        app.buttons["cropImportImage"].tap()
        let trailing = field("cropHandle.trailing")
        XCTAssertTrue(trailing.waitForExistence(timeout: 10), app.debugDescription)
        // Keep the left 30% of the landscape screenshot, which leaves a portrait image.
        let width = field("cropArea").frame.width
        let start = trailing.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: -width * 0.7, dy: 0)))
        capture("Cropping an import")
        app.buttons["doneImageEdit"].tap()
        XCTAssertTrue(app.navigationBars["Review Import"].waitForExistence(timeout: 5), app.debugDescription)
        assertValue(of: screenshot, is: "Portrait")
        app.buttons["saveImport"].tap()

        // The saved transaction keeps the cropped image.
        openTab("Transactions")
        row(containing: "125,000").tap()
        XCTAssertTrue(app.navigationBars["Edit Transaction"].waitForExistence(timeout: 5), app.debugDescription)
        let attachment = app.buttons["attachmentImage"]
        reveal(attachment)
        assertValue(of: attachment, is: "Portrait")

        // The viewer zooms right away; rotating needs Edit.
        attachment.tap()
        let viewer = field("imageViewer")
        XCTAssertTrue(viewer.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(viewer.value as? String, "100%")
        XCTAssertFalse(app.buttons["rotateImage"].exists)
        XCTAssertFalse(app.buttons["cropImage"].exists)
        viewer.pinch(withScale: 3, velocity: 3)
        let zoomed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "100%"), object: viewer)
        XCTAssertEqual(XCTWaiter.wait(for: [zoomed], timeout: 5), .completed, app.debugDescription)
        app.buttons["editImage"].tap()
        app.buttons["rotateImage"].tap()
        capture("Editing an attachment")
        app.buttons["doneImageEdit"].tap()
        app.buttons["closeImage"].tap()
        assertValue(of: attachment, is: "Landscape")
        app.buttons["saveExpense"].tap()
        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 5), app.debugDescription)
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
        XCTAssertTrue(app.navigationBars["Dashboard"].waitForExistence(timeout: 5))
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
            let added = app.alerts["Added to Transactions"]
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
    private func dismissAlert(_ title: String) {
        XCTAssertTrue(app.alerts[title].waitForExistence(timeout: 10), app.debugDescription)
        app.alerts[title].buttons["OK"].tap()
    }
    /// `title` is the open screen's, when the tab isn't at its first screen.
    private func openTab(_ name: String, title: String? = nil) {
        let tab = app.tabBars.buttons[name]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), app.debugDescription)
        tab.tap()
        XCTAssertTrue(app.navigationBars[title ?? name].waitForExistence(timeout: 5), app.debugDescription)
    }
    private func addAccount(_ name: String, balance: String) {
        let add = app.buttons["addAccount"]
        reveal(add)
        add.tap()
        enter("accountName", name)
        if !balance.isEmpty { enter("accountBalance", balance) }
        app.buttons["saveAccount"].tap()
        XCTAssertTrue(app.buttons["accountRow.\(name)"].waitForExistence(timeout: 5), app.debugDescription)
    }
    private var rows: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "expenseRow."))
    }
    private func row(containing text: String) -> XCUIElement {
        let row = rows.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        return row
    }
    private func assertValue(of element: XCUIElement, is value: String) {
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 5), .completed,
                       "Expected \(value), found \(String(describing: element.value)). \(app.debugDescription)")
    }
    private func assertLabel(of element: XCUIElement, contains text: String) {
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 5), .completed, app.debugDescription)
    }
    /// Confirmation dialogs are sheets on some iOS versions and popovers on others.
    private func confirm(_ label: String) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.last { $0.isHittable }
            ?? app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), app.debugDescription)
        button.tap()
    }
    private func allowNotificationsIfAsked() {
        let appAllow = app.alerts.buttons["Allow"]
        let systemAllow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if appAllow.waitForExistence(timeout: 2) { appAllow.tap() }
        else if systemAllow.waitForExistence(timeout: 2) { systemAllow.tap() }
    }
    /// A multi-line text field is a text view to XCTest.
    private func field(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
    private func enter(_ identifier: String, _ text: String) {
        let field = field(identifier)
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        reveal(field)
        // The trailing edge puts the insertion point after any existing text.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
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
