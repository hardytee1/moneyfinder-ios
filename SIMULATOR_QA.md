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
