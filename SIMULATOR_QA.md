# MoneyFinder simulator verification — 31 October 2026

**PASS: 65 checks — 59 unit/integration tests and 6 UI tests, with zero failures.**

Verified on iPhone 18 Pro / iOS 27.0 using Xcode 27.1 (27A9275, iOS 27.1 SDK). The simulator Release build and final test build also passed. The app was additionally exercised on iPhone 17 Pro / iOS 26.5 for fallback behavior and large-text/dark rendering.

The full run completed successfully in Xcode. Machine-local result bundles and logs are not committed; use the command below to reproduce the checks.

## Workflows exercised

- Manual amount validation, category selection, saving, Undo with category restoration, editing category and merchant/note, persistence after relaunch, deletion, and week/month navigation.
- Back Tap setup instructions and selecting a synthetic receipt from the actual system Photos picker.
- Actual Vision OCR and Foundation Models structured generation, followed by screenshot review and explicit saving.
- Draft preservation after Close, recovery after relaunch, and discard.
- Exact screenshot duplicate blocking, similar-purchase warnings, and explicit duplicate override.
- Separate totals for IDR and USD rather than combining incompatible minor units.
- Daily reminder permission, enabling and disabling.
- Dark appearance at the largest accessibility text size, inspected in the iOS 26.5 simulator.

## Changes made while verifying

- Added a Done control and interactive keyboard dismissal to screenshot review, so the decimal keyboard does not obstruct the rest of the form.
- Accepted explicit currency labels at amount edges, such as `IDR 125.000` and `Rp125.000`. Amounts still require screenshot evidence and independent numeric validation. Arbitrary words, embedded codes, and mismatched currencies remain invalid.
- Added a native XCUITest target, a synthetic receipt fixture, accessibility identifiers, and DEBUG-only test intake/storage. Tests use their own SwiftData and import directories. Release builds exclude the test-intake hooks.

## Repeat the checks

Use a disposable iPhone simulator with a working on-device model runtime. List devices with `xcrun simctl list devices available`, then replace `SIMULATOR_UUID` below and run:

```sh
scripts/test-simulator.sh SIMULATOR_UUID -derivedDataPath /tmp/MoneyFinder-QA
```

The script seeds a synthetic receipt in Photos and runs the existing tests plus the UI suite. It uses simulator ad-hoc signing, which does not require an Apple development team. The UI tests exercise real OCR and model calls rather than fabricated model responses. The receipt fixture is test data, not a real purchase.

## Runtime-specific findings and remaining checks

- iOS 26.5: the model reported availability but generation failed in Apple's model service with a missing prompt-template diagnostic. OCR/manual fallback, image picking, saving, and duplicate protection were exercised successfully there.
- iOS 27.0: live structured generation succeeded on the sample receipt. This proves that sample, not accuracy across all receipt layouts, languages, currencies, or transaction types. Generation can still fail; drafts and manual correction remain necessary.
- Back Tap hardware, a Shortcut launched by iOS outside the app, first-use Shortcut permissions, and locked/background/terminated-device behavior require a physical iPhone. The UI tests invoke the real App Intent handler inside the test app; that is not proof of the complete OS Shortcut handoff.
- The reminder UI enabled/disabled successfully; this check does not wait until 8 PM to observe delivery.
- The installed runtimes do not include iOS 17, so baseline iOS 17 behavior was not executed in a simulator during this session.
- Large-text/dark rendering was checked visually. A complete VoiceOver audit was not performed.

Your existing expenses and import files were not reset. Existing working-tree changes were preserved.


## Screenshot evidence

The automatic AI-populated review was captured during a successful Photos-import case; the remaining workflow screenshots come from the final complete run. Every receipt shown is synthetic.

- [AI-populated review](docs/qa/2026-10-31/ai-populated-review.png)
- [OCR text](docs/qa/2026-10-31/ocr-text.png)
- [Separate currency totals](docs/qa/2026-10-31/currency-totals.png)
- [Recovered draft](docs/qa/2026-10-31/recovered-draft.png)
- [Explicit duplicate override](docs/qa/2026-10-31/duplicate-warning.png)
- [Reminder enabled](docs/qa/2026-10-31/reminder.png)
- [Back Tap instructions](docs/qa/2026-10-31/back-tap-setup.png)
- [Dark mode with maximum Dynamic Type](docs/qa/2026-10-31/dark-accessibility.png)


## Ready-made Shortcut follow-up and iPhone launch

The **Add Capture Shortcut** button now opens a ready-made Capture Spending workflow in Apple’s Shortcuts app. The actions and screenshot input binding are prepared; users only confirm Add Shortcut and choose the Back Tap assignment in Settings.

Three targeted UI checks passed after this change: native Shortcut confirmation and return to the preserved manual draft, the updated Back Tap setup plus Photos import, and manual save/Undo/edit/persistence/delete. The earlier 65-check full run remains the baseline; a full 66-check run was not repeated for this installer follow-up.

On 1 November 2026, a signed Debug build passed for the physical iPhone, the app installed successfully, and CoreDevice confirmed activation on Hardy’s iPhone (iOS 27.2). No Back Tap gesture or live capture was performed on the phone. The two MoneyFinder simulators were shut down; an unrelated Funtastic4 simulator was left alone.


Installer screenshots: [home button](docs/qa/2026-11-01/add-shortcut-button.png) · [Apple’s Add Shortcut confirmation](docs/qa/2026-11-01/shortcut-installer.png).


## On-device image-model follow-up — 1 November 2026

Xcode 27.1 / physical iPhone on iOS 27.2: 62 unit/integration checks and two focused UI checks passed. The UI checks cover retry preserving an edited merchant and recovered draft, explicit save, separate currency totals, and exact duplicate protection. UI readiness now waits for extraction state rather than the old success-message wording. No MoneyFinder simulator was launched for this work.

The production extraction path now sends an oriented image attachment and supporting OCR to the default Apple on-device Foundation Model on iOS 27. Its live synthetic-image check passed for:

| Input | Expected result verified |
| --- | --- |
| Paid restaurant receipt | IDR 60,000; Food |
| Dinner bank transfer showing IDR 790,000.00 | IDR 790,000; Food |
| Denpasar restaurant receipt, no printed currency, Grand Total 512.937, NOT PAID | IDR 512,937; Food; unpaid warning |
| Indonesian bank transfer with car-service remarks | IDR 3,356,814; Transport |

The fourth case was added after the 64-check run; the focused live-image test was then rerun successfully across all four cases. These are synthetic regression examples, not a broad model-accuracy evaluation. No real financial screenshots were committed or sent to a cloud service. Unit checks also validate normalized numeric outputs and preservation of existing review fields. The new model behavior is not yet separately verified on iOS 26's OCR-only fallback. The earlier simulator QA screenshots remain historical evidence, not screenshots of the new image-model build.

Reproduce using an unlocked, trusted iOS 27+ phone with Apple Intelligence available. Set `PHONE_UDID` from `xcrun devicectl list devices` and `APPLE_TEAM` to your signing team, then run:

```sh
xcodebuild -project MoneyFinder.xcodeproj -scheme MoneyFinder \
  -destination "platform=iOS,id=$PHONE_UDID" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$APPLE_TEAM" -only-testing:MoneyFinderTests \
  -only-testing:MoneyFinderUITests/MoneyFinderUITests/testIntentOCRReviewSaveAndExactDuplicateProtection \
  -only-testing:MoneyFinderUITests/MoneyFinderUITests/testDraftSurvivesRelaunchAndCanBeDiscarded test
```

Older pending drafts are not silently overwritten: open one and tap Retry extraction to fill missing fields while retaining existing entries. Back Tap gesture/permissions and locked/background capture remain separate, unverified hardware checks.


## Real-document image rejection recovery

A read-only diagnostic replay on the same physical iPhone reproduced the user's failed bank screenshot: the original image request raised `LanguageModelError` with “May contain unsafe content.” A separate OCR-to-model document transcription succeeded. With the clarified factual-transcription prompt, the production image path then returned the expected amount and currency for that same screenshot. The temporary private replay did not save/discard any draft or expense, and its test method, private contents, and diagnostic logging are excluded from the repository.

Durable synthetic coverage now exercises the actual routing helper: one text request after an image rejection; stopping if the text model also declines; no fallback without OCR; no extra request for rate limits; and error messages that omit debug contents. The prior four live synthetic image cases also passed with the revised prompt. All requests use the default Apple on-device model, with its normal protections.

Final recovery verification on the physical phone: all 25 import tests and the retry/draft-reopen UI test passed, including the four live image examples. The temporary private replay was removed before this final run. This was focused verification; the entire unit/UI suite was not repeated for the recovery change. MoneyFinder was then launched normally with the user's existing drafts preserved.


## Capture-first UX implementation and review

The implementation received an independent review and corrective passes before device verification. Review fixes covered legacy draft decoding, source/permission snapshots, interrupted automatic attempts, duplicate revalidation, onboarding state/presentation, incoming-capture routing, exact-entry Undo, cleanup idempotence, and isolated test preferences.

The current experience opens five-step resumable setup on first launch, then uses Insights as home. Setup can be skipped/resumed, and only an intake event after the saved test-start time can verify the handoff. A persisted old draft cannot satisfy that test. Automatic saving is opt-in at intake and also checked at processing time. Legacy/manual/previously opted-out/attempted captures stay review-only. Inferred currency and invalid/uncertain payment details require review; category uncertainty alone can remain Uncategorized. Eligible captures show their saved amount with Added / Undo / Edit actions. The model normalizes unambiguous transaction dates to ISO, including localized month names and bank timestamps.

Physical-device validation used Xcode 27.1 and Hardy’s iPhone / iOS 27.2. No MoneyFinder simulator was launched. The 70-unit/integration + 3-new-UI run passed, followed by focused eligibility checks. Manual entry/Undo/edit/delete and pending-draft retry/recovery/discard also passed as separate UI checks. The original Edit UI assertion incorrectly expected a note in the entry-row label; it was corrected to reopen the expense and verify the persisted note. No production UI was changed merely to satisfy that assertion.

| Device UI flow | Behavior verified |
| --- | --- |
| First launch and setup | Welcome, Skip, resumed step, old capture rejected as test evidence, new intake accepted across relaunch, Finish returns to usable dashboard |
| Automatic capture → Undo | Exact expense removed, zero saved entries after relaunch, draft restored, opening it does not save again |
| Automatic capture → Edit | Editor opens, note persists, editor returns to dashboard, no redundant pending draft |
| Manual spending | Dashboard Add route, save, Undo, category editing, periods, persistence and deletion |
| Pending review | Retry preserves merchant edit; Close works; relaunch restores draft; discard removes it |

Unit coverage exercises conservative legacy JSON through ImportStore, source/permission non-promotion when identical pending bytes arrive again, automatic eligibility including failed/unpaid/opt-out/inferred-currency/attempted/invalid cases, exact and similar duplicates at the commit boundary, and repeat cleanup. Live on-device model examples cover paid food, dinner bank transfer, unpaid receipt and Indonesian car-service payment. These are regression examples, not an accuracy benchmark.

Synthetic device screenshots, visually inspected:

- [First-use onboarding](docs/qa/2026-11-01/capture-first/onboarding-welcome.png)
- [New capture received during setup](docs/qa/2026-11-01/capture-first/capture-test-received.png)
- [Automatic Added confirmation](docs/qa/2026-11-01/capture-first/automatic-added.png)
- [Dashboard after editing a saved capture](docs/qa/2026-11-01/capture-first/dashboard.png)

Use the physical-device command in README.md. UI-test expense/draft storage and capture/reminder preferences use the MONEYFINDER_UI_SESSION UUID; real user data/preferences are not reset. Photos-selection testing requires an explicitly seeded synthetic library and is not run against a personal photo library.

Limits: no bank-notification ingestion/detection is implemented; Settings offers honest optional Notification/Wallet setup guidance. Back Tap assignment remains manual. The UI fixtures invoke the real App Intent, but do not prove the physical gesture, first-use Shortcut execution permissions, lock-screen delivery, or all background conditions. New setup/automatic flows have not been separately verified on iOS 17/18/26 or at maximum Dynamic Type. Model suggestions can be wrong. The original daily reminder is still optional; it does not detect transactions.

Final candidate verification after the currency/fingerprint guards, normalized-date prompt, and presentation guards: all 30 import checks plus onboarding verification and automatic Edit passed on the physical phone. The live image cases now also assert normalized transaction dates. The broader 70-unit/3-UI pass and separate manual/recovery UI passes above remain the supporting baseline; the entire unit/UI suite was not rerun after those focused final changes. A device lock paused the final run; it resumed successfully after the user unlocked the phone.

## AI services fallback — 17 December 2026

Verified on the iPhone 18 Pro / iOS 27.2 simulator using Xcode 27.2, with Apple Intelligence simulated as unsupported (`-SimulateNoAppleIntelligence YES`). Full run: 98 passed, 1 skipped, 1 failed. The Release build also succeeded.

- **Unit (15 new):** request format for Claude, OpenAI, Gemini and custom servers; keys in headers only; service order; one OCR-only request after a rejected image; no repeat after a rate limit; no next request after stopping; failure text that never repeats the server's message; the same amount and eligibility checks as on-device output; Keychain storage and reload.
- **UI (2 new):** adding and checking a custom server in Settings, then a capture read by it and saved automatically; stopping a request that never finishes. Both use a synthetic HTTP server inside the test runner.
- **Local servers:** plain `http://` was reached at `127.0.0.1`, `localhost`, a private network IP address and a `.local` name.
- **Skipped:** `testBackTapInstructionsAndPhotoPickerImport`, which needs `MONEYFINDER_SEEDED_PHOTOS`.
- **Failed:** `testAutomaticCaptureUndoReturnsToPendingReviewWithoutResaving`. The on-device model marked its synthetic receipt as not a purchase, so the capture correctly stayed in review instead of being saved automatically. It failed 4 of 4 repeats, and also 4 of 4 on the code from before the AI services change, whose model prompts are identical.

Not verified: real requests to Claude, OpenAI or Gemini (no API keys were used); iOS 17, 18 and 26 runtimes; a physical iPhone without Apple Intelligence, including the local-network permission prompt.

## Accounts, planning, statistics and backup — 18 December 2026

Verified on the iPhone 18 Pro / iOS 27.2 simulator using Xcode 27.2. Full run: 124 passed (108 unit, 16 UI), 1 skipped, 0 failed. The Release build also succeeded. The chart's tap gesture was added after that run; the unit tests and the planning UI test were repeated with it.

- **Unit (21 new):** balances with payments, income, transfers and transfers between currencies; which account a capture goes to; filters and day grouping; date and time at UTC+14 and UTC−11; budgets; statistics; repeats at month end and from 29 February; reminder times and the 60-notification limit; custom, removed and historical categories; image reduction and deletion with its transaction; backup round trip, restore over changed data, and refusal of damaged, foreign and newer files. The existing legacy-store test now also covers the new fields and models.
- **UI (4 new, others updated for the tabs):** one Cancel and one Save in the form; discarding changes; balances after a payment and a transfer; filters by account and type; recording a planned payment and its effect on a budget; adding a category while entering a transaction.
- **By hand, with sample data:** saving a backup to Files and restoring it into an empty ledger; attaching an image from Photos; the 35 pending reminders iOS held for three sample plans (names, amounts, 9 AM the day before); dark mode, and Dashboard, Planning and Transactions at a very large accessibility text size.
- **Skipped:** `testBackTapInstructionsAndPhotoPickerImport`, which needs `MONEYFINDER_SEEDED_PHOTOS`.

Not verified: a reminder actually arriving, or opening Planning when tapped; a physical iPhone; iOS 17, 18 and 26 runtimes; updating a real installed copy with existing data (only the legacy-store test covers migration); backups with many images; a full VoiceOver audit.
