# MoneyFinder for iOS

A private, on-device spending tracker built with SwiftUI.

## Capture-first experience

First launch opens a five-step Capture Finder setup: explain Back Tap, choose automatic saving, install the ready-made shortcut, assign Back Tap, and test a new capture. Skip for now preserves the current step and opens the dashboard. Reopen setup from the dashboard card or Settings. Only a new incoming capture after the test starts can verify the shortcut handoff; MoneyFinder cannot inspect the Back Tap assignment itself.

**Insights is home:** weekly/monthly totals, a prominent Needs review section, and saved entries. Totals remain separate by currency and stored scale, with no conversion. Use **Add → Manual spending** or **Add → Import screenshot** for the supporting entry paths. Manual entry retains validation, save confirmation and Undo; saved expenses can be edited or deleted. New entries default to Uncategorized, and historical categories are preserved.

## Back Tap setup

During setup, tap **Add Capture Shortcut**, then confirm **Add Shortcut** in Apple’s Shortcuts app. The published shortcut is named **Capture Spending** and already connects **Take Screenshot → MoneyFinder: Import Screenshot**. Installing it requires internet and iOS 18 or later; users do not assemble actions.

In iOS Settings, choose **Accessibility → Touch → Back Tap → Double Tap → Capture Spending**. iOS requires the user to make this selection. The app does not claim to assign Back Tap or open an unsupported Back Tap settings destination. The ordinary Screenshot system action alone does not send an image to MoneyFinder.

Show a completed payment or receipt and trigger the shortcut. MoneyFinder stores the image privately and routes it to processing. Captures arriving during setup or another modal wait until that screen is dismissed. Pending items remain accessible from **Needs review** or **Review screenshots**.

## Automatic saving and review

Automatic saving is opt-in and can be changed in Settings. The preference is recorded when a new Shortcut capture arrives. Enabling it later does not upgrade old, manual, or previously opted-out drafts; receiving the same pending image again does not promote it either.

A successful extraction identifying a completed outgoing expense, with a valid amount/currency/date/category and no exact or possible duplicate, may be saved automatically. Uncategorized is valid. The app shows **Added to Insights** with the amount and **Undo**, **Edit**, and **Done** actions. Undo removes that exact expense and restores a review-only draft. Edit opens the saved expense and returns to the dashboard afterward.

Unpaid/unclear transactions, inferred currencies, missing fields, unavailable/failed extraction, and possible duplicates stay in Needs review without affecting totals. Category suggestions can be changed later. Exact screenshot fingerprints prevent repeat saves; the same date/amount/currency requires an explicit manual duplicate override. Automatic commits never override similar duplicates.

Every automatic attempt is persisted before its ledger commit. Interrupted/attempted captures return conservatively to manual review. A successful expense save remains saved even if temporary-image cleanup fails; duplicate protection prevents another ledger write. Cleanup can be retried and is idempotent.

**Retry extraction** fills missing fields while preserving existing review entries. **Close** persists the draft; **Discard Import** removes it. Latest edits made since the last persistence may be lost if the app terminates abruptly. Saving or discarding removes MoneyFinder’s private image copy; Photos originals remain untouched.

## On-device AI

The model normalizes both numeric totals and unambiguous transaction dates; timestamps and localized month names are interpreted by the model, while invalid or future dates are rejected.

On iOS 27+, the default Apple Foundation Model receives the oriented image and supporting Vision OCR. iOS 26 interprets OCR text only. Eligible image failures can make one fresh text-only on-device request; both requests retain Apple’s normal protections. Rate limits, cancellation and service failures do not trigger another request. Fallback is identified in review, and declines/input limits/timeouts/unsupported languages have specific guidance without exposing private debug contents.

Model suggestions can be wrong. Users can leave automatic saving off and review every capture, or correct/Undo automatically saved entries. One transaction per image is supported. Import review supports IDR, USD, EUR, GBP, SGD, AUD and JPY. No screenshot or OCR text is uploaded. Older/unavailable model devices retain OCR and manual entry. Manual entry and image import support iOS 17; the Shortcut intent requires iOS 18.

## Notifications and privacy

Captured expenses receive in-app Added feedback; pending items appear in Needs review. Settings includes optional setup guidance and official Apple links for iOS 27 notification automations and Wallet transaction triggers. **Automatic bank-notification intake and transaction detection are not implemented.** Do not pass notification text to the image-import action. Notifications may describe income, failed payments, refunds or duplicates.

The daily 8 PM reminder remains optional and off by default. It is not a transaction-detection mechanism. Notification permissions remain controlled by iOS.

All expense data stays on device using SwiftData and private draft storage. There is no account, backend, analytics or cloud sync.

## Build and verify

Open MoneyFinder.xcodeproj and select the MoneyFinder scheme. For a physical iPhone, configure your signing team. Keep the current bundle identifier if using the published shortcut; a different identifier requires a matching workflow.

Set PHONE_UDID from xcrun devicectl list devices and APPLE_TEAM to your signing team:

```sh
xcodebuild -project MoneyFinder.xcodeproj -scheme MoneyFinder \
  -destination "platform=iOS,id=$PHONE_UDID" -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$APPLE_TEAM" -only-testing:MoneyFinderTests \
  -only-testing:MoneyFinderUITests/MoneyFinderUITests/testOnboardingSkipResumeAndNewCaptureVerification \
  -only-testing:MoneyFinderUITests/MoneyFinderUITests/testAutomaticCaptureUndoReturnsToPendingReviewWithoutResaving \
  -only-testing:MoneyFinderUITests/MoneyFinderUITests/testAutomaticCaptureEditReturnsToDashboard test
```

DEBUG UI tests require -uiTesting and a valid MONEYFINDER_UI_SESSION UUID. Expense/draft storage and capture/reminder preferences are isolated by session. Add -testOnboarding to exercise first-use setup; other UI tests bypass the initial wizard. Synthetic intake invokes the real App Intent. These helpers are excluded from Release builds. The Photos-selection test requires an explicitly seeded synthetic library; it must not select a personal image on an unseeded phone.

See [SIMULATOR_QA.md](SIMULATOR_QA.md) for exact device checks, historical simulator evidence, and remaining hardware limits. Back Tap gesture timing, first-use execution permission, and locked/background delivery require separate hardware validation. Passing an App Intent fixture does not prove every OS capture condition.

Shortcut source, signed workflow and publication instructions: [Shortcuts/README.md](Shortcuts/README.md).
