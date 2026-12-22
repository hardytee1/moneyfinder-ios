# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

MoneyFinder is a private, on-device iOS money tracker (accounts, transactions, planned payments, budgets) built with SwiftUI and SwiftData. There's no backend, account, analytics or cloud sync, and no third-party dependencies. The one network path is optional: without Apple Intelligence, captures can be read by AI services the user adds with their own API keys. The main input is a screenshot capture: Back Tap runs the "Capture Spending" Shortcut, which hands the screenshot to an App Intent. Vision OCR and Apple's on-device Foundation Model then pull out the amount, currency, date, merchant and category.

- Deployment target is iOS 17 (manual entry and Photos import). The App Intent needs iOS 18. On-device AI extraction needs iOS 26 (OCR text only) or iOS 27 (image plus OCR). Code that touches these APIs must stay behind `#available`. The AI services fallback must keep working on iOS 17, so it can't use `@Generable` or other FoundationModels types.
- Language mode is Swift 5. Tests use XCTest only (no Swift Testing).
- `README.md` holds Mermaid flowcharts of the implemented user flows. `SIMULATOR_QA.md` records what has and hasn't been verified on simulators and devices. Update the matching flowchart when you change a flow.
- Bank-notification and Wallet transaction ingestion are **not** implemented. Settings only links to Apple's setup guidance. Don't describe them as features.

## Build and test

`xcode-select` on this machine may point at the Command Line Tools. If so, `xcodebuild` fails until `DEVELOPER_DIR` points at a full Xcode. The script defaults to `/Applications/Xcode.app/Contents/Developer`.

Full suite on a simulator. The script boots the simulator, adds the synthetic receipt to Photos, turns off parallel testing and uses ad-hoc signing:

```sh
xcrun simctl list devices available
scripts/test-simulator.sh <SIMULATOR_UUID> -derivedDataPath /tmp/MoneyFinder-QA
```

Run a single test class or method by passing `-only-testing` through the script (extra arguments go straight to `xcodebuild`):

```sh
scripts/test-simulator.sh <SIMULATOR_UUID> -only-testing:MoneyFinderTests/ScreenshotImportTests
scripts/test-simulator.sh <SIMULATOR_UUID> -only-testing:MoneyFinderUITests/MoneyFinderUITests/testDraftSurvivesRelaunchAndCanBeDiscarded
```

Physical device: get `PHONE_UDID` from `xcrun devicectl list devices` and set `APPLE_TEAM` to the signing team. The full command is in README.md under "Build and verify".

Testing notes:
- UI tests and some import tests call the **real** Vision OCR and Foundation Models. They need a simulator or device whose on-device model runtime works. On the iOS 26.5 simulator, generation failed inside Apple's service.
- UI tests must run serially. The scheme marks them non-parallelizable and the script passes `-parallel-testing-enabled NO`.
- The test that selects from Photos skips unless the test runner sees `MONEYFINDER_SEEDED_PHOTOS=1`. With xcodebuild, pass `TEST_RUNNER_MONEYFINDER_SEEDED_PHOTOS=1`. Only use it with a seeded synthetic library, never a personal one.
- Fixtures must be synthetic. Never commit real receipts, bank screenshots or OCR text.

## Xcode project file

`project.pbxproj` lists every file explicitly. There are no file-system-synchronized groups, and the IDs are hand-written (`A000…`, `B000…`, `F000…`, `QA000…`). **A new Swift file must be added to the pbxproj by hand**: a `PBXFileReference`, a `PBXBuildFile`, a group entry, and the target's Sources build phase. Otherwise it isn't compiled.

The bundle ID `com.sienta01.MoneyFinder` and `ImportScreenshotIntent` are hard-coded in the published Shortcut. If you change either one, the Shortcut must be re-signed and republished, and `CaptureShortcut.installationURL` updated. See `Shortcuts/README.md`.

## Architecture

### Two stores, one boundary
- **Ledger**: the SwiftData models listed in `LedgerStore.models`. A model missing from that list can't be fetched, so add new ones there, and build containers with `LedgerStore.makeContainer` (tests too). Only `Expense` entries count toward totals. `Expense` holds payments, income and transfers (`kind`); the name is historical and existing stores depend on it. New stored properties need a default or must be optional, or existing stores won't open.
- **Drafts**: the `ImportStore` actor (`Imports/ImportStore.swift`) stores pending screenshots as files at `Application Support/ScreenshotImports/<uuid>/{image,draft.json}`, not in SwiftData. Intake writes to a `.pending-<uuid>` staging folder, then renames it in one step. The image never changes after that, and edits rewrite only `draft.json`. That includes rotate and crop: a draft's `imageEdit` (quarter turns left, then a crop measured on the turned image) is applied only to the attachment at commit. Extraction and fingerprints always use the untouched image. `remove` deletes the image first, and running it again is safe.
- `ImportExpenseCommit.save` is the **only** way a draft becomes an expense. It revalidates every field and checks for an exact duplicate (`importFingerprint`, the image's SHA-256) and a similar one (same amount, currency and date). A similar duplicate can be overridden only by an explicit manual save, never by an automatic one. It always stores the screenshot as the entry's `ExpenseAttachment` (via `AttachmentImage.prepared`, like a manual attachment); a draft with no readable image throws `screenshotUnavailable`, so test drafts that are saved need image data.

### Accounts, planning and statistics
- Balances are never stored. `AccountLedger.balances` computes them from the opening balance and transactions. Editing a balance changes the opening balance.
- An entry's currency must equal its account's (`CurrencyProfile`, code and scale). The editor, `ImportExpenseCommit.account(for:)` and backup validation enforce this. A transfer between currencies stores the received amount in `destinationAmountMinorUnits`.
- `AccountLedger.preferred` (first active account in that currency, by `sortOrder`) is the default for new entries and captures. A draft uses it until the user chooses (`accountChosen`).
- Spending means `kind == .payment`. Filter by kind wherever entries are added up; transfers are neither spending nor income.
- A `PlannedPayment` reaches the ledger only through `PlannedPaymentLedger.record`. `startsAt` anchors repeats, so month-end dates don't drift; change it only when the user changes the date or frequency.
- Planned-payment reminders are the app's only notifications; there is no daily reminder to log spending. `RootView` reschedules them whenever a `PlannedPaymentSnapshot` changes. Views don't schedule them. Add any field that affects a notification to the snapshot. Each sync also removes the repeating `daily-spending-reminder` left by earlier versions.
- Category values are strings: `ExpenseCategory` (also the list of answers the capture models may give), `IncomeCategory` (`income.*`) and `CustomCategory` (`custom.<uuid>`). Show them through `ledgerDirectory.categories`. Removed custom categories are archived, so old entries keep their name.
- `LedgerBackup` is the backup format, and `restore(in:mode:)` merges it (adds missing IDs only) or replaces the ledger with it. When you add a stored property or model, add it there too (optional, so older files still decode), with a round-trip test. Raise `currentVersion` only if older app versions must refuse the file.
- `BackupService` handles the files, ported from Coffee Development Kit: on this iPhone (Documents/Backups), in a folder linked with a security-scoped bookmark, and automatic backups, which `RootView` starts when the scene enters the background. Its file methods can wait on iCloud, so call them off the main thread. Automatic backups must never save an empty ledger, and pruning must never remove a manual backup.
- `UIFileSharingEnabled` puts Documents in the Files app, so keep anything the user shouldn't see or edit in Application Support. It's in `MoneyFinder/Info.plist`, which is merged with the generated one, because Xcode silently ignores `INFOPLIST_KEY_` settings it doesn't know. Check the built app's Info.plist when you add a key.

### Screens
- `RootView` owns the tabs, shared sheets (transaction form, capture review, onboarding, photo picker) and `CaptureInbox`. Other views open those through `AppRouter`. Its `.environment` modifiers must stay after its `.sheet` modifiers, or sheets don't receive them.
- Every sheet's content needs `.holdsIncomingCaptures()`, so an arriving capture waits instead of failing to open on top of it. Settings is a tab, not a sheet, so sheets opened from it need their own. For system sheets such as the file picker, use `.holdsIncomingCaptures(while:)` on the presenting view.
- Full-screen images use `ImageViewer` (zoom is a `UIScrollView`). A transaction's image needs Edit before rotate and crop, and Done replaces its data (a destructive re-encode, kept only when the form is saved). Review Import offers Rotate Left and Crop directly, and they change only the draft's `imageEdit`. `CGRect` is `Hashable` only from iOS 18, so `ImageEdit` hashes by hand.
- `CurrencyAmountField` has no keyboard toolbar on purpose. Forms have one Cancel and one Save, in the navigation bar.

### Capture pipeline
1. `ImportScreenshotIntent` calls `ImportStore.receive(source: .capture, automaticSaveAllowed:)`. Whether auto-save is allowed is decided **at intake** from the current preference. The intent then writes `captureLastEvent` and `pendingScreenshotImport` to `CapturePreferences.defaults` and posts `.captureReceived`. `RootView` responds by opening the review screen through `CaptureInbox`. Photos imports and camera photos (`cameraImport` in `Imports/CameraCapture.swift`, which re-encodes the photo as an upright JPEG without metadata) go through the same `receive` call with `source: .manual`. The camera isn't available on simulators, so Take photo is hidden there.
2. `ScreenshotExtraction.extract` runs OCR (`ScreenshotOCR`), then the `@Generable ScreenshotFields` model request. On iOS 27 it sends the image plus OCR, and an eligible image failure gets exactly one text-only retry (`imageOrText`). On iOS 26 it sends OCR text only. Rate limits, cancellation and service failures never cause another request, and if the text model refuses, extraction stops. Model output is untrusted, so amounts and currencies are revalidated with `ImportValidation` and `CurrencyAmount`.
   - Without Apple Intelligence, `extract` calls `AIRouter.readScreenshot` instead (see "AI services fallback").
   - A printed time (`timeText`, checked by `ImportValidation.minuteOfDay`) goes to `ImportDraft.minuteOfDay`, which the commit saves as is. Without one, `fillCaptureTimeIfNeeded` uses the capture time for a same-day capture only; Photos imports get no time.
3. `ImportReviewView.autoSaveIfEnabled` sets `automaticSaveAttempted` and saves the draft **before** writing to the ledger. If the app is interrupted, the capture goes back to manual review. Undo deletes that exact expense and restores the draft as review-only.

Auto-save is deliberately conservative (`ImportExpenseCommit.automaticallyEligible`). Drafts that are manual, legacy, opted out, already attempted, have an inferred currency, or have `amountNeedsReview` set are never auto-saved. `amountNeedsReview` is set when the model's `normalizedAmount` disagrees with an unambiguous parse of the copied `amount` text. In that case the printed value is used. `ImportDraft` has a hand-written decoder with conservative defaults for older JSON (`currencyInferred = true`, `automaticSaveAllowed = false`). A new draft field needs a `CodingKeys` entry and a `decodeIfPresent` with a safe default.

### AI services fallback
Ported from the sibling Coffee Development Kit project (`AIRouter`, `AIKeyStore`, `CloudAIClient`, `AIServicesView`).
- `AppleIntelligence.isAvailable` is the only switch. While it's true, nothing is ever sent to a service, even if the on-device request fails.
- `AIRouter` tries `AIKeyStore.usableServices` in the user's order. A 400/422 for an image gets one OCR-only request to the same service; any other failure moves to the next service. Cancellation must throw `CancellationError` and never start another request.
- `CloudScreenshotFields` (plain `Decodable` with a hand-written JSON Schema) and the `@Generable ScreenshotFields` share `ScreenshotFieldValues` and the descriptions in `ScreenshotFieldGuide`. Both go through `ScreenshotExtraction.applying`. When you add a field, change both; `testCloudSchemaMatchesOnDeviceFields` checks them.
- Keys live only in the Keychain. Text stored with a draft uses `CloudAIError.summary`, never the server's message, which could echo the receipt.
- Default model IDs are in `AIProvider.defaultModel`. Providers retire them, so check the provider's deprecations page before changing them.

### Money and dates
- Amounts are stored as `Int64` minor units, and each expense keeps its own `currencyCode` and `currencyFractionDigits`. Totals are grouped by code and scale and never converted (`CurrencySpendingTotals`). Parsing and validation live in `Models/CurrencyAmount.swift`. Imports support exactly the currencies in `ImportValidation.codes`; IDR and JPY have 0 decimal places.
- `occurredAt` is a canonical calendar day: noon in a UTC-based calendar (`SpendingDate.canonicalDate`, `periodCalendar`). The time of day is separate: `minuteOfDay`, in local wall-clock minutes, nil when unknown. Never invent one. Date comparisons and week/month bucketing go through `SpendingDate` and `PeriodSpendingCalculator`, not raw `Date` math. `SpendingDateMigration` canonicalizes older records once at launch.
- `Expense.categoryRawValue` keeps historical values (for example the old default `food`). New entries default to `uncategorized`. Don't relabel existing records.

### Preferences and onboarding
- `CapturePreferences` and `CaptureOnboardingView` live in `Imports/ShortcutInstallerView.swift`. Capture and onboarding preferences must use `CapturePreferences.defaults`, not `UserDefaults.standard`, so UI-test sessions stay isolated.
- The five-step setup saves its position in `captureSetupStep`. The handoff counts as verified only when an intake event (`captureLastEvent`) arrives after `captureTestStartedAt`. An existing draft doesn't count.

### DEBUG-only test hooks (compiled out of Release)
- With `-uiTesting` plus a `MONEYFINDER_UI_SESSION` UUID, `SimulatorTestSupport` gives the session its own SwiftData store, import directory and `UserDefaults` suite.
- `MONEYFINDER_UI_IMAGE` (a base64 image) runs the real `ImportScreenshotIntent` at launch. `-testOnboarding` shows the setup wizard, which UI-test sessions otherwise skip. `-seedSampleData` fills an empty store with sample accounts, transactions, plans and budgets.
- `-SimulateNoAppleIntelligence YES` makes `AppleIntelligence.status` report an unsupported iPhone, to exercise the AI services path.
- Launch-argument defaults such as `-captureAutoSaveEnabled YES` and `-captureSetupStep 2` preset preferences.
- New test hooks must stay inside `#if DEBUG`.
