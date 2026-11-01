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
