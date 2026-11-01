# MoneyFinder for iOS

A private, on-device spending tracker built with SwiftUI.

## What it does

- Logs any kind of spending with an amount, date, and optional category.
- Opens straight into a native amount-and-date form, with validation, save confirmation, and Undo.
- Keeps weekly and monthly totals in a separate Insights screen, opened from the toolbar. Totals are separated by currency and stored scale; no currency conversion is performed.
- Lets you move between weeks or months and review the entries in the selected period.
- Lets you edit or delete an entry when something needs correcting.
- Offers an optional daily local reminder at 8:00 PM in Settings, accessible from Insights.
- Stores all data on the device with SwiftData. There is no account, backend, analytics, or cloud sync.

New entries default to Uncategorized. Categories can be changed later; historical categories are preserved. There is no sign-in flow.

## Run it

1. Open `MoneyFinder.xcodeproj` in Xcode.
2. Select the `MoneyFinder` scheme and an iPhone simulator.
3. Press **Run**.

The project targets iOS 17 or later. For a physical iPhone, choose your development team and replace the example bundle identifier in the target’s Signing & Capabilities settings.

For automated checks, choose a disposable simulator UUID from `xcrun simctl list devices available` and replace `SIMULATOR_UUID` below. The script seeds a synthetic photo and runs the unit/integration and native UI suites. Use iOS 27.0 for the live model check; iOS 26.5 has a simulator model-service failure, although the OCR/manual fallback was verified there.

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  scripts/test-simulator.sh SIMULATOR_UUID \
  -derivedDataPath /tmp/MoneyFinder-QA
```

## Project layout

- `Models`: the SwiftData expense model and integer-minor-unit currency handling.
- `Services`: weekly/monthly period aggregation and fixed-time local reminder scheduling.
- `Views`: the default logging form, optional Insights screen, entry editor, period summary, and reminder settings.
- `MoneyFinderTests`: currency, period-boundary, reminder-component, persistence, import, and live model checks.
- `MoneyFinderUITests`: native simulator workflows and a synthetic receipt fixture.
- `scripts/test-simulator.sh`: seeds the Photos fixture and runs the suites with simulator ad-hoc signing.

The Debug build supports `-seedSampleData`, `-showInsights`, `-showImports`, and `-showAddExpense` (focus the main amount field) launch arguments for visual QA. These paths are excluded from Release builds.

The interface uses system SwiftUI navigation, forms, buttons, date pickers, segmented controls, and sheets. Control appearance follows the installed OS. Simulator verification used Xcode 27.1 with the iOS 27.1 SDK and iOS 27.0/26.5 runtimes; see [SIMULATOR_QA.md](SIMULATOR_QA.md) for coverage and limits. Dark appearance and Dynamic Type use semantic system styles, with adaptive light/dark accent colors.


## Screenshot import and Back Tap

Tap **Add Capture Shortcut** on the home screen (or in **Imports → Set up Back Tap**), then confirm **Add Shortcut** in Apple’s Shortcuts app. The ready-made **Capture Spending** workflow already connects **Take Screenshot → MoneyFinder: Import Screenshot**; users do not build the actions themselves. This installer requires internet access and iOS 18 or later.

Then assign **Capture Spending** in **Settings → Accessibility → Touch → Back Tap → Double Tap**. iOS still requires this one-time system setting. Open **Imports** to review drafts or import an existing image. Assigning the system Screenshot action alone does not send anything to MoneyFinder. The app attempts to open the incoming draft automatically; pending drafts also remain accessible in Imports.

Screenshots are stored privately on device before processing. On iOS 27+, Apple's on-device Foundation Model receives the screenshot directly alongside supporting Vision OCR and suggests transaction details and a category. On iOS 26, it interprets OCR text only. If image analysis declines or cannot process a screenshot and OCR text is available, the app makes one text-only on-device model request and identifies that fallback in the review message. Rate limits and service failures do not trigger another request. If the model is unavailable, or extraction fails, recognized text and manual fields remain available. Declined documents, input limits, busy-model responses, timeouts, and unsupported-language errors show specific guidance without exposing private model debug content. No screenshot or OCR text is uploaded. The Shortcut action requires iOS 18; manual entry and in-app image import retain iOS 17 support.

Review and explicitly save each import before it affects totals. Missing dates/currencies require input. Exact screenshot repeats are detected using a fingerprint; matching date/amount/currency entries prompt a duplicate warning. The first release supports one purchase per image and IDR, USD, EUR, GBP, SGD, AUD, or JPY in import review; manual spending retains the existing app currency behavior. Transfers paying for goods or services can be expenses. Unpaid receipts and uncertain transactions retain extracted fields with a payment warning; they are never saved automatically. Amount normalization and category interpretation are performed by the model, with numeric and supported-value validation in code. Model suggestions can be wrong and must be checked against the image.

**Retry extraction** fills missing fields while preserving existing amounts, currency selections, merchants, dates, and assigned categories. Use it to reprocess drafts created by an older build. **Close** keeps the edited draft for later. **Discard Import** removes it. Saving removes the app's temporary image; Photos originals remain untouched. If cleanup fails after saving, the fingerprint prevents the same draft from saving again and Close retries cleanup.

### Validation and remaining device checks

Simulator QA on 31 October 2026 passed 65 checks (59 unit/integration tests and 6 UI tests) on iOS 27.0, including a live Foundation Models structured-generation check. Automated coverage includes Vision reading a synthetic receipt, draft deduplication/recovery/cleanup, amount/date validation, categories/fingerprints, and opening a legacy SwiftData store without relabeling historical expenses. The existing currency, period, reminder, persistence, and amount-field suites are included.

Back Tap capture timing, Shortcut first-use permissions and app handoff, locked-device behavior, must still be checked on an unlocked physical iPhone. Direct image-based Foundation Models extraction has now been exercised on the physical phone using synthetic examples; see SIMULATOR_QA.md for the exact coverage. A signed Debug build was installed and activated on Hardy’s iPhone on 1 November 2026. This proves installation and launch; the actual Back Tap gesture and capture workflow still need to be exercised on the phone. Configure your own Signing & Capabilities team for other checkouts. These checks must pass before calling the Back Tap integration device-verified.


The 31 October simulator pass also fixed import keyboard dismissal and amounts returned with explicit currency labels. See [SIMULATOR_QA.md](SIMULATOR_QA.md) for screenshots and the distinction between simulator checks and remaining physical-device validation. UI test storage and synthetic intake are opt-in DEBUG paths and are excluded from Release builds.


The ready-made installer and its readable workflow source are documented in [Shortcuts/README.md](Shortcuts/README.md). The installer was verified by adding the workflow through the native Shortcuts confirmation screen, then returning to MoneyFinder with an unfinished manual expense preserved.
# Capture-first flow

Insights is the app home. Capture Finder setup installs the existing Capture Spending shortcut, explains the manual Back Tap assignment path, and lets the user opt into automatic saving. iOS does not provide a supported MoneyFinder deep link that assigns Back Tap, so setup keeps the Settings path as the fallback.

Automatic saving is conservative and uses the existing revalidating import commit: only a completed outgoing expense with a valid amount, supported currency, date, and no exact or possible duplicate is saved. Other captures remain as durable screenshot drafts under Review screenshots. Saved captures remain editable; cleanup failures do not trigger a second ledger save. Daily reminders remain optional in Settings and are not the capture confirmation mechanism.

First launch presents resumable Capture Finder setup. Skipping leaves the setup card on Insights; setup can be reopened from Settings. Setup is only marked tested after a new Capture Spending intake is received. Optional Shortcuts notification and Wallet transaction automations are documented in Settings, but MoneyFinder does not currently parse arbitrary notification text or monitor bank activity.
