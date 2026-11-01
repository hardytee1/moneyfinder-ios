# General spending and screenshot import

Status: implemented locally — 65 simulator checks pass on iOS 27.0, including live structured model generation; simulator Debug and Release builds pass. Physical-device Back Tap and actual OS Shortcut handoff validation remain outstanding.

## Problem and why now

The user wants MoneyFinder to track all spending, with categorization available later, and to capture expenses by double-tapping the back of an iPhone. A screenshot should reach the app, where OCR and Apple's on-device Foundation Models help prepare an expense and suggest a category. There is no stated deadline.

## Proposed first release

- Replace food-and-drinks-specific copy with general spending language. Manual amount/date entry stays quick; category is optional and defaults to Uncategorized.
- Offer a small editable category selection: Food & drinks, Groceries, Transport, Shopping, Bills, Entertainment, Health, Other, and Uncategorized. Custom category creation and category analytics are deferred.
- Configure Back Tap to run a Shortcut: Take Screenshot → MoneyFinder's Import Screenshot action. Include setup instructions; users configure Back Tap themselves.
- Import one transaction per image. Extract amount, currency, merchant, and transaction date; suggest a category when supported. Missing or ambiguous fields remain visibly unresolved.
- Automatically create a persistent import draft, then show a review form. User confirmation converts it into an expense. Drafts do not affect spending totals. Users can skip categorization and change it later.
- Include an in-app image picker using the same import pipeline, both as a fallback and for existing screenshots. A Share extension is deferred unless the handoff investigation demonstrates it is necessary.
- Keep OCR, extraction, and draft storage on device. No account, backend, or cloud model dependency. Retain imported images only while their drafts need them; remove temporary images after confirmation or discard. Do not delete anything from the user's Photos library.

## Existing capability to reuse

The SwiftData Expense already stores categoryRawValue and note, but the current initializer sets every new expense to food. Preserve existing records and their stored categories; do not relabel historical data. Reuse CurrencyAmount integer-minor-unit validation, SpendingDate behavior, the editor, persistence error handling, and weekly/monthly aggregation. Existing working-tree changes must be preserved.

## Implementation sequence and validation

1. **Prove the handoff first.** Create a minimal image-accepting App Intent and a Shortcut. On a physical iPhone, verify that Back Tap captures the originating screen before any app opening, passes the image, and opens or queues a recoverable draft. Check first-use permissions, app terminated/background/foreground, locked-device behavior, and repeated invocation. Document actual limitations and supported OS/toolchain. Investigate newer screenshot automations only as an optional enhancement; do not make them a baseline dependency.
2. **Generalize expenses.** First add migration/persistence checks for historical records and Uncategorized entries, then expose optional categories in add/edit flows and update copy/reminders. Verify old amounts, dates, and totals survive unchanged. Add merchant/source metadata only where the review flow needs it, using migration-compatible defaults.
3. **Build a durable draft import path.** Define draft state separately from Expense; persist incoming image data before processing, enforce file-size/type limits, and handle interrupted imports. Validate no expense or total changes until confirmation, and no duplicate processing from retries. Use image fingerprints for exact repeats; flag similar merchant/date/amount transactions for review rather than automatically deleting them.
4. **Add OCR and structured extraction.** Use Vision text recognition; preserve useful line layout for totals and labels. Use availability-gated on-device Foundation Models for typed candidate fields and category suggestions. Treat screenshot text as untrusted data, not instructions. Independently validate amounts, currency, dates, and category values against OCR evidence. Do not invent missing values or treat model confidence as certainty. When the model is unavailable or its language is unsupported, provide OCR-assisted manual review. Keep the existing iOS 17 manual flow unless the spike exposes a concrete reason to change the minimum OS.
5. **Build review and recovery.** Show image preview, editable extracted fields, category suggestion, missing-field messages, and potential duplicate warnings. Require an explicit Save for the first release; retain the draft if saving fails. Allow discard and later review from an import inbox. Explicitly resolve ambiguous dates/currencies; do not silently replace a missing transaction date with the capture date.
6. **Add setup guidance and end-to-end verification.** Document Shortcut creation/installation and Settings → Accessibility → Touch → Back Tap → Double Tap. Show AI availability and the fallback path. Test VoiceOver, Dynamic Type, dark mode, offline operation, and a real device with and without an available model.

## Test evidence required

Use synthetic/redacted fixtures for a receipt and a payment confirmation, including Indonesian rupiah formatting, decimal currencies, multiple totals, missing dates, blank screenshots, failed/pending payments, transfers, refunds, and repeated captures. Only completed outgoing purchases should be proposed as expenses; other transaction types need clarification or manual handling. Unit-test parsing/validation, draft-to-expense conversion, retry behavior, duplicate detection, category edits, and migration. Run the existing project tests. OCR/model integration gets fixture-based checks, with model output judged by field correctness rather than exact wording. Physical-device handoff and actual Foundation Models execution require separate manual evidence; simulator results alone are insufficient.

## Deferred

Silent saving without review, multiple transactions from a single image, bank synchronization, income/refund accounting, currency conversion, custom category management, cloud extraction, and automatic monitoring of the entire Photos library.

## Open decisions and readiness

Proposed defaults are review-before-save, on-device processing, optional categories, and continued manual support on iOS 17. Confirm these defaults when reviewing this plan. Scope was confirmed and the implementation is complete locally. The automatic handoff is wired through an image-accepting App Intent (iOS 18+) and persisted routing state; extraction uses Vision and availability-gated Foundation Models (iOS 26+). The existing iOS 17 manual and image-picker paths remain. Readiness is **needs device validation** before release: actual Back Tap capture timing, Shortcut permission prompts, foreground/background/terminated handoff, locked-device behavior, and live model accuracy must be verified on a signed physical-device install. Simulator automation is not evidence that these hardware behaviors work.

## Apple references checked

- Back Tap actions and shortcuts: https://support.apple.com/en-mide/guide/iphone/iphaa57e7885/ios
- App Intents file input: https://developer.apple.com/documentation/appintents/intentfile
- Vision text recognition: https://developer.apple.com/documentation/vision/recognizetextrequest
- Foundation Models availability: https://developer.apple.com/documentation/FoundationModels/generating-content-and-performing-tasks-with-foundation-models
- Newer Shortcuts screenshot automation, optional investigation: https://developer.apple.com/videos/play/wwdc2026/310/


## Implementation verification

- 57 tests passed on the MoneyFinder Design QA iOS 26.5 simulator, including 17 screenshot-import checks. These cover OCR on a synthetic receipt, staged-write recovery, persistent deduplication, explicit draft-to-ledger conversion, duplicate override, legacy store migration, category edits, mixed-currency totals, and UTC+14 date validation.
- Simulator Debug build and unsigned iPhone Release build passed. The Imports inbox was rendered and visually inspected in the simulator.
- Independent RAMA review findings were fixed and rechecked: mixed-currency totals, Undo category preservation, orphaned-image recovery, and canonical-date validation.
- The checkout has pre-existing uncommitted changes. They were preserved. No commit, push, or signed device installation was performed.


## Follow-up simulator verification — 31 October 2026

Implemented native UI automation and verified manual save/Undo/edit/delete, period navigation, Photos import, OCR, live structured generation, draft recovery, exact/similar duplicates, mixed-currency totals, and reminder controls. Fixed import keyboard dismissal and explicit currency labels in extracted amounts. Final complete run: 59 unit/integration tests plus 6 UI tests, zero failures. See SIMULATOR_QA.md for screenshots, repeatable commands, runtime-specific model limitations, and remaining hardware checks.


## Ready-made Shortcut installation

The home-screen **Add Capture Shortcut** button opens the published Capture Spending installer in Apple’s Shortcuts app. Users confirm Add Shortcut; the Take Screenshot and MoneyFinder import actions are pre-connected. The same button appears in Imports → Set up Back Tap. Users still select Capture Spending for Back Tap in iOS Settings; no silent system-settings changes are attempted. The readable source and signed workflow are in Shortcuts/. A home-screen photo-picker replacement was discarded after the user clarified the request and is not included in this change.

The native installer confirmation, updated setup/image-picker flow, and manual logging/editing regression tests passed. A signed Debug build was installed and activated on the physical iPhone on 1 November 2026. Hardware Back Tap execution remains unverified; the two MoneyFinder simulators were shut down to reduce Mac load.


## Direct image interpretation

On iOS 27+, the default Apple on-device Foundation Model receives the original image attachment, its orientation, and supporting Vision OCR. iOS 26 retains OCR-to-model extraction. No cloud provider, backend, or bundled third-party model is introduced.

The model interprets source number formatting and returns a normalized numeric total plus transaction fields and category. Code validates numeric range/precision and supported values; it no longer requires exact OCR substrings or rejects all transfers. Unpaid or uncertain transactions retain suggestions with a warning and still require explicit Save. Inferred currency is identified in the review message. Retry extraction fills missing fields while preserving existing review entries, including drafts created by earlier builds.


## Recovery when image analysis declines a real document

A private read-only replay on the physical phone reproduced an image-model rejection that the synthetic examples missed. The prompt now specifies factual document transcription without financial decisions or advice. If the image request is declined, exceeds context, or reports unsupported image content/capability, recognized text can be sent once to a fresh default on-device model session. Both requests retain Apple's normal model protections; a text-model rejection stops extraction. Missing OCR, rate limits, cancellation, and other service errors do not start another request. Review identifies text fallback and provides specific failure guidance. Existing edits and the explicit-save requirement remain unchanged.


## Capture-first UX follow-up

Insights is now the root destination, with pending attention above the saved entry list and secondary manual/image Add actions. Five-step onboarding persists progress, opt-in and a timestamp-based new-capture handoff test; Skip keeps setup resumable. The published workflow remains named Capture Spending. Direct assignment of Back Tap is not claimed.

Automatic logging is limited to new captures with permission granted at intake and still enabled at processing, successful structured extraction, a completed outgoing expense, explicit currency evidence and valid required fields. The existing commit boundary rechecks exact/similar duplicates. Attempt state is persisted before committing; interrupted or already-attempted items stay review-only. Added confirmation provides exact-entry Undo and Edit, with recovery for cleanup failures. Old/manual/previously opted-out drafts cannot be promoted by enabling the preference or resending the same pending image. Date normalization is delegated to the on-device model; ambiguous dates remain empty.

Root presentation defers incoming review during setup or another review/editor and rechecks state after asynchronous loading. All drafts remain discoverable even when an incoming pointer is delayed. Bank/Wallet automation setup is explanatory guidance only; notification-text ingestion is outside this implementation. See SIMULATOR_QA.md for device verification and limitations.
