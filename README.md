# MoneyFinder for iOS

A private, on-device money tracker built with SwiftUI: accounts, payments, income, transfers, planned payments and budgets. iPhones without Apple Intelligence can optionally use your own AI API key to read captures.

## Capture-first experience

First launch opens a five-step Capture Finder setup: explain Back Tap, choose automatic saving, install the ready-made shortcut, assign Back Tap, and test a new capture. Skip for now preserves the current step and opens the dashboard. Reopen setup from the dashboard card or Settings. Only a new incoming capture after the test starts can verify the shortcut handoff; MoneyFinder cannot inspect the Back Tap assignment itself.

## The five tabs

- **Dashboard** is home: captures that need review, this month's spending and income, your balance, and recent transactions. Balance lists the three accounts with the most transactions in the last 30 days; Show More lists the rest.
- **Planning** holds upcoming planned payments (subscriptions, bills, expected income) and budgets.
- **Transactions** lists everything, one month at a time and grouped by day. Search by note, category, account or amount; a search covers every month unless you chose dates. Filter by type (payments, income, transfers), by date range or all dates, and by account. Each row shows the category icon, category, date and time, account and notes.
- **Statistics** shows spending over a week, month or year, spending by category, income, and the change from the previous period.
- **Settings** holds accounts, categories, backups, Capture Finder options and AI services.

Use **Add → New transaction**, **Add → Import screenshot** or **Add → Take photo** on Dashboard or Transactions. A photo of a receipt or payment screen is read the same way as a screenshot. Take photo appears only on an iPhone with a camera, not in the simulator. Totals remain separate by currency and stored scale, with no conversion. New entries default to Uncategorized, and historical categories are preserved.

**Accounts.** Each account has its own currency. You enter what's in it now; payments, income and transfers move the balance from there. New transactions and captures go to the first account in their currency, and you can choose another in the form or in review. Put accounts in order under Settings → Accounts. Transactions recorded without an account, including everything saved before accounts existed, don't affect a balance. Accounts with transactions are archived, never deleted, so history stays complete.

**Transactions.** The form has one Cancel and one Save. It takes a type, amount, account, category, date and time, notes, and one image from Photos. A transaction saved from a screenshot always gets that screenshot as its image. Tap an image to view it: pinch or double-tap to zoom, and tap **Edit** to rotate or crop it. Images are stored as JPEG copies of at most 1600 pixels, without the original's metadata. A transfer between two currencies asks for the amount that arrived. You can add your own categories with a name, icon and color, from the form or in Settings → Categories.

**Planned payments** never enter the ledger by themselves. Tap the check mark to record one as paid today or on its due date, or to skip it; it then moves to its next due date. A reminder is optional for each one and arrives at 9 AM on the day you choose.

**Budgets** limit spending per week, month or year, for selected categories or for everything. Income and transfers don't count.

## User flowcharts

These diagrams describe the implemented capture-first experience. System-controlled steps are marked **iOS**. Captures affect totals only after a successful automatic or explicit save. Notification/Wallet automation is guidance only; it does not currently deliver transactions to MoneyFinder.

### Main flow: capture to spending

```mermaid
flowchart TD
    A([Open MoneyFinder]) --> B{First launch?}
    B -->|Yes| C[Guided capture setup]
    B -->|No| D[Dashboard]
    C -->|Finish or skip| D
    D --> E{User action}
    E -->|View spending| F[Transactions by month, or Statistics]
    E -->|New transaction| G[Choose type; add amount, account, category, date, time, notes and image]
    G --> H[Save or Cancel]
    H --> D
    E -->|Import screenshot| I[iOS photo picker]
    I --> J[Review-only image draft]
    E -->|Take photo| IC[iOS camera]
    IC --> J
    J --> R[Needs review]
    E -->|Return to payment app| K[Show completed payment or receipt]
    K --> L[Back Tap runs Capture Spending]
    L --> M[Persist new capture and intake permission]
    M --> N[Extraction: Apple Intelligence, or your AI service without it]
    N --> O{Eligible new capture with auto-save enabled?}
    O -->|No| R
    O -->|Yes| P{Exact or possible duplicate?}
    P -->|Yes| R
    P -->|No| Q[Persist attempt and revalidate at commit]
    Q -->|Commit fails| R
    Q -->|Commit succeeds| S[Add expense, with the screenshot as its image, to its account and totals; clean up the draft]
    S --> T[Added confirmation with saved amount]
    T -->|Done| D
    T -->|Edit| U[Edit saved expense]
    U --> D
    T -->|Undo| V[Remove exact saved expense and restore review-only draft]
    V --> R
    R --> W[Correct, rotate or crop the image, retry, save, close or discard]
    W --> D
```

### Onboarding and Back Tap assignment

```mermaid
flowchart TD
    A[First launch or reopen setup] --> B[Resume saved step]
    B --> C[1. Explain Back Tap and where screenshots are processed]
    C --> D[2. Choose automatic saving or review every capture]
    D --> E[3. Add Capture Shortcut]
    E --> F{iOS opens installer?}
    F -->|No| G[Show opening error and allow retry]
    G --> E
    F -->|Yes| H[iOS Shortcuts: confirm Add Shortcut]
    H --> I[Return to MoneyFinder]
    I --> J[4. Open iOS Settings manually]
    J --> K[Accessibility → Touch → Back Tap → Double Tap]
    K --> L[Select Capture Spending]
    L --> M[5. Begin test and record start time]
    M --> N[Trigger a capture and return]
    N --> O{New intake event after test began?}
    O -->|No or only old drafts| P[Keep setup unverified]
    P --> N
    O -->|Yes| Q[Show New capture received]
    Q --> R[Finish and mark handoff tested]
    R --> S[Dashboard opens pending result]
    B -->|Skip at any step| T[Preserve progress and choices]
    T --> U[Dashboard with setup card]
    U -->|Reopen from card or Settings| B
    M -->|Set up later| T
```

The implementation restores the saved step directly; the numbered sequence shows the full journey. Receiving a new capture verifies the shortcut handoff, not an inspection of the user's Back Tap assignment. Incoming review waits until setup is dismissed.

### Extraction, fallback and automatic-save eligibility

```mermaid
flowchart TD
    A[Load private screenshot] --> B{Previously processed?}
    B -->|Yes| C[Restore last persisted fields]
    C -->|User chooses Retry| D[Recognize text with Vision]
    B -->|No| D
    D -->|OCR error| E[Show reading error and keep manual review]
    D --> F{On-device model available?}
    F -->|No| X{AI service added and ready?}
    X -->|No| E
    X -->|Yes| Y[Send image plus OCR to the first service]
    Y -->|Image not accepted and readable OCR| Z[Ask the same service once with OCR only]
    Y -->|Succeeds| J
    Z -->|Succeeds| J
    Y -->|Fails| V{Another service in the list?}
    Z -->|Fails| V
    V -->|Yes| Y
    V -->|No| E
    Y -->|User stops reading| E
    F -->|Yes, iOS 27 or later| G[Interpret oriented image plus OCR]
    F -->|Yes, iOS 26 with readable OCR| H[Interpret OCR text]
    G --> I{Image request succeeds?}
    I -->|Yes| J[Normalize amount, unambiguous date and printed time; check amount against printed total; suggest category]
    I -->|No| K{Eligible image failure and readable OCR?}
    K -->|Yes| H
    K -->|No| E
    H -->|Text request fails| E
    H -->|Text request succeeds| J
    J --> L[Apply missing fields and preserve existing entries; a same-day capture without a printed time uses its capture time]
    L --> M{New capture, opt-in at intake and still enabled?}
    M -->|No| E
    M -->|Yes| N{Successful completed outgoing expense with valid fields, explicit currency and amount matching printed total?}
    N -->|No, including inferred currency| E
    N -->|Yes| O{Already attempted, exact duplicate or similar expense?}
    O -->|Yes| E
    O -->|No| P[Persist automatic attempt before financial write]
    P --> Q[Commit rechecks eligibility and duplicates]
    Q -->|Success| R[Added confirmation]
    Q -->|Failure| E
```

A retry fills missing fields; it does not automatically save a previously processed review draft. Old, manual and previously opted-out drafts cannot be promoted by enabling auto-save or resending identical pending bytes. On device, rate limits, cancellation and service failures do not start another request, a text-model rejection stops extraction, and nothing is handed to an AI service. Without Apple Intelligence, each AI service is tried at most once per extraction, apart from the one OCR-only request and one request without a strict schema when a server rejects those formats. Stopping never starts another request. Ambiguous/missing dates remain for review; category uncertainty alone may remain Uncategorized.

### Review, duplicate protection and recovery

```mermaid
flowchart TD
    A[Needs review or pending import] --> B[Open screenshot, fields and warnings]
    B -->|Rotate, crop or tap to zoom| BE[Change only the image to be kept]
    BE --> B
    B --> C{Exact screenshot already saved?}
    C -->|Yes| D[Disable another save; Close retries cleanup]
    C -->|No| E[Correct amount, currency, date, time, merchant and category]
    E --> F{Valid required fields?}
    F -->|No| E
    F -->|Yes| G{Same date, amount and currency already saved?}
    G -->|Yes| H{User confirms separate expense?}
    H -->|No| B
    H -->|Yes| I[Explicit Save]
    G -->|No| I
    I --> J[Revalidate and write expense with the screenshot as its image]
    J -->|Failure| K[Keep draft and show error]
    K --> B
    J -->|Success| L[Remove temporary image and draft]
    L -->|Success| M[Return to dashboard; totals include expense]
    L -->|Cleanup failure| N[Expense remains saved; prevent duplicate save]
    N --> D
    D -->|Cleanup succeeds| M
    D -->|Cleanup fails| K
    B -->|Close| O[Persist edited draft and dismiss]
    O --> P[Resume later from Needs review or Imports]
    P --> B
    B -->|Discard| Q{Confirm discard?}
    Q -->|Cancel| B
    Q -->|Yes| R[Remove private image and draft]
    R -->|Success| S[Dismiss without adding spending]
    R -->|Failure| K
    B -->|App terminates| T[Keep image and last persisted draft state]
    T --> P
```

Photos originals are untouched. Latest edits since the last persistence may be lost on abrupt termination. If an automatic attempt is interrupted, it returns conservatively to review; an expense already committed remains protected against repeat saving. Undo removes the specific automatically saved expense, and its restored draft is not automatically saved again.

### Supporting flows: entering and finding transactions

```mermaid
flowchart TD
    A[Dashboard or Transactions] --> B{Choose action}
    B -->|Add → New transaction| C[Choose Payment, Income or Transfer]
    C --> D[Amount, account, category, past-or-today date, time, notes, image]
    D -->|Tap image| DV[Zoom; Edit to rotate or crop; Done replaces the image]
    DV --> D
    D -->|New Category| E[Name, icon and color; then selected in the form]
    E --> D
    D --> F{Valid amount, and two different accounts for a transfer?}
    F -->|No| G[Disable Save and show validation]
    G --> D
    F -->|Yes| H[Save]
    H -->|Failure| I[Keep edits and show error]
    I --> D
    H -->|Success| A
    D -->|Cancel with changes| J{Discard changes?}
    J -->|Keep editing| D
    J -->|Discard| A
    D -->|Cancel without changes| A
    A -->|Tap an entry| K[Edit the same fields; currency stays fixed]
    K --> F
    K -->|Delete| L{Confirm permanent deletion?}
    A -->|Swipe Delete| L
    L -->|Cancel| A
    L -->|Confirm| M[Delete entry and its image; rollback on failure]
    M --> A
    B -->|Transactions tab| N[Current month, grouped by day]
    N -->|Previous or Next| N
    N -->|Type, dates or account| O[Filtered list and totals]
    O -->|Reset Filters| N
    N -->|Search| S[Matches from every month, or from the chosen dates, with totals]
    S -->|Clear search| N
    S -->|Tap an entry| K
    B -->|Tap an account| O
```

### Supporting flows: planning and reminders

```mermaid
flowchart TD
    A[Planning] --> P{Section empty?}
    P -->|No plans yet| Q[Add Planned Payment button]
    P -->|No budgets yet| R[Add Budget button]
    P -->|Has items| B{Choose action}
    Q --> C
    R --> L
    B -->|Add More, or Add menu| C[Name, amount, due date, repeat, reminder, category, account]
    C -->|Reminder chosen| D{iOS notification permission allowed?}
    D -->|Not asked yet| E[iOS permission prompt]
    E --> F[Save plan]
    D -->|Yes| F
    D -->|No| G[Save plan; form explains notifications are off]
    F --> H[Schedule upcoming reminders at 9 AM]
    H -->|Reminder tapped| A
    B -->|Check mark on a plan| I{Paid, received or skipped?}
    I -->|Paid today or on due date| J[Add transaction]
    J --> K[Move plan to next due date, or remove a one-time plan]
    I -->|Skip| K
    K --> H
    I -->|Cancel| A
    B -->|Tap a plan| C
    B -->|Tap a budget| L
    B -->|Edit on a section| T[Delete buttons on that section's rows; check marks and Add More hidden]
    T -->|Delete| U{Confirm deleting?}
    U -->|Delete| V[Remove it; a plan's reminders go too]
    V -->|Last one removed| P
    U -->|Cancel| T
    T -->|Done| B
    B -->|Add More, or Add menu, for budgets| L[Name, limit, period, categories]
    L --> M[Show spent, left or over for the current period]
```

### Supporting flows: settings, backup and restore

```mermaid
flowchart TD
    A[Settings tab] --> B{Choose}
    B -->|Accounts| C[Add, edit, reorder, archive or restore]
    B -->|Categories| D[Add, edit or remove your own]
    B -->|Backup & Restore| E{Choose}
    E -->|Export| F[iOS: choose where to save the file]
    E -->|Back up now| G[Save to this iPhone or the linked folder]
    E -->|Link a folder| P[iOS: choose a folder, for example in iCloud Drive]
    P --> E
    E -->|Automatic Backups| Q[Choose how often and where]
    Q --> R{Leaving the app: backup due and something to save?}
    R -->|Yes| T[Save it; keep the 10 most recent automatic ones there]
    R -->|No| U[Do nothing]
    E -->|Restore| H[Tap a listed backup, or iOS: choose a file]
    H --> I{Readable, undamaged and from this version or older?}
    I -->|No| J[Explain why; change nothing]
    I -->|Yes| K{Merge or replace?}
    K -->|Cancel| E
    K -->|Merge| V[Add only what is missing, in one save; roll back on failure]
    K -->|Replace| L[Replace all data in one save; roll back on failure]
    V --> M[Reschedule planned-payment reminders]
    L --> M
    B -->|Capture Finder| N[Auto-save preference and setup]
    B -->|AI Services| O[Add, check, reorder, turn off or delete your own API keys]
    B -->|Notification or Wallet guidance| S[Open official setup information; no transaction ingestion]
```

## Backup and restore

A backup is one JSON file with your transactions and their images, accounts, planned payments, budgets, your categories and the app currency. The file isn't encrypted, so anyone who can open it can read it. Screenshots still waiting for review and AI service keys aren't included.

**Settings → Backup & Restore** offers:

- **Export Backup…** saves the file wherever you choose in Files.
- **Back Up on This iPhone** saves it in the app's own folder, which the Files app shows under **On My iPhone → MoneyFinder → Backups**. These backups are deleted with the app.
- **iCloud Drive Folder**: link a folder once, and **Back Up to** that folder needs no file picker. In iCloud Drive, backups sync to your other devices. Access uses the system file picker, so there is no iCloud sync of the app's data itself. Any folder that Files can open works.
- **Automatic Backups** are off until you turn them on. They run daily, weekly or monthly, when you leave the app and one is due, and go to this iPhone or the linked folder. The 10 most recent are kept in each place; backups you make yourself are never removed. An empty ledger is never backed up automatically, so a fresh install can't push out useful backups. If one fails, the reason is shown there and it is tried again the next time you leave the app.
- **Restore**: tap a listed backup, or choose **Restore from File…**.

MoneyFinder reads and checks the whole file first and shows what it contains, then you choose:

- **Merge** adds what isn't in MoneyFinder yet and leaves everything else as it is, including later edits. Items you deleted since the backup come back. A screenshot you imported again isn't added twice. Accounts it adds go last in the order, so new entries keep their default account.
- **Replace Everything** deletes what's in MoneyFinder first. You can't undo it.

A damaged file, another app's file or a backup from a newer version is refused without changing anything.

**Moving to a new iPhone:** export to iCloud Drive or link a folder there. On the new iPhone, install MoneyFinder and open **Restore from File…**. Add your AI service keys again.

## Back Tap setup

During setup, tap **Add Capture Shortcut**, then confirm **Add Shortcut** in Apple’s Shortcuts app. The published shortcut is named **Capture Spending** and already connects **Take Screenshot → MoneyFinder: Import Screenshot**. Installing it requires internet and iOS 18 or later; users do not assemble actions.

In iOS Settings, choose **Accessibility → Touch → Back Tap → Double Tap → Capture Spending**. iOS requires the user to make this selection. The app does not claim to assign Back Tap or open an unsupported Back Tap settings destination. The ordinary Screenshot system action alone does not send an image to MoneyFinder.

Show a completed payment or receipt and trigger the shortcut. MoneyFinder stores the image privately and routes it to processing. Captures arriving during setup or another modal wait until that screen is dismissed. Pending items remain accessible from **Needs review** or **Review screenshots**.

## Automatic saving and review

Automatic saving is opt-in and can be changed in Settings. The preference is recorded when a new Shortcut capture arrives. Enabling it later does not upgrade old, manual, or previously opted-out drafts; receiving the same pending image again does not promote it either.

A successful extraction identifying a completed outgoing expense, with a valid amount/currency/date/category and no exact or possible duplicate, may be saved automatically. Uncategorized is valid. The app shows **Added to Transactions** with the amount and **Undo**, **Edit**, and **Done** actions. Undo removes that exact expense and restores a review-only draft. Edit opens the saved expense and returns to the dashboard afterward.

Unpaid/unclear transactions, inferred currencies, amounts that disagree with the printed total, missing fields, unavailable/failed extraction, and possible duplicates stay in Needs review without affecting totals. Category suggestions can be changed later. Exact screenshot fingerprints prevent repeat saves; the same date/amount/currency requires an explicit manual duplicate override. Automatic commits never override similar duplicates.

Every automatic attempt is persisted before its ledger commit. Interrupted/attempted captures return conservatively to manual review. A successful expense save remains saved even if temporary-image cleanup fails; duplicate protection prevents another ledger write. Cleanup can be retried and is idempotent.

**Retry extraction** fills missing fields while preserving existing review entries. **Close** persists the draft; **Discard Import** removes it. Latest edits made since the last persistence may be lost if the app terminates abruptly. **Rotate Left** and **Crop** sit under the screenshot, and tapping it opens it full screen to zoom; neither needs an Edit step there. They change only the image saved with the transaction. The details are always read from the whole screenshot, and duplicate checks use the screenshot as it arrived. Saving keeps a reduced copy of the screenshot, rotated and cropped as reviewed, as the transaction's image, then removes the draft. Discarding removes the draft and its image. Photos originals remain untouched. A draft whose screenshot is missing or unreadable can't be saved; discard it and import the screenshot again.

## On-device AI

The model normalizes numeric totals, unambiguous transaction dates and printed times; timestamps and localized month names are interpreted by the model, while invalid or future dates and malformed times are rejected. When the screenshot shows no time, a Back Tap capture of a same-day payment takes the time the screenshot was taken; a Photos import or camera photo gets no time unless you add one in review. MoneyFinder also parses the total exactly as the model copied it. If that printed total reads unambiguously as a different value (for example IDR 60.000 normalized to 60), the printed total is used, the review asks the user to check the amount, and the capture is never saved automatically.

On iOS 27+, the default Apple Foundation Model receives the oriented image and supporting Vision OCR. iOS 26 interprets OCR text only. Eligible image failures can make one fresh text-only on-device request; both requests retain Apple’s normal protections. Rate limits, cancellation and service failures do not trigger another request. Fallback is identified in review, and declines/input limits/timeouts/unsupported languages have specific guidance without exposing private debug contents.

Model suggestions can be wrong. Users can leave automatic saving off and review every capture, or correct/Undo automatically saved entries. One transaction per image is supported. Import review supports IDR, USD, EUR, GBP, SGD, AUD and JPY. While Apple Intelligence is available, no screenshot or OCR text is uploaded. Without it, the app keeps to OCR and manual entry unless you add an AI service. Manual entry and image import support iOS 17; the Shortcut intent requires iOS 18.

## AI services for iPhones without Apple Intelligence

When Apple Intelligence isn't available (unsupported iPhone, iOS 17 or 18, turned off, or still downloading), **Settings → AI Services** lets you add your own API keys. It works on every iOS version the app supports.

| Provider | Default model | Notes |
| --- | --- | --- |
| Claude (Anthropic) | `claude-opus-5-5` | Messages API with JSON-schema output. Effort and server-side refusal fallbacks are sent only to models that accept them. |
| OpenAI | `gpt-6.1-terra` | Chat Completions with a strict JSON schema. |
| Gemini (Google) | `gemini-3.8-flash` | `generateContent` with a response schema. |
| OpenAI-compatible server | none | LM Studio, Ollama, OpenRouter and similar. The key is optional. Plain `http://` works for servers on your own network. |

- Services are tried **top to bottom**. If one fails (bad key, quota, network, refusal), the next is tried, then the capture stays in Needs review for manual entry. Use Edit to reorder; swipe to turn a service off or delete it.
- **Check Key and Load Models** confirms the service answers and lists its models. Providers retire models, so use it if a default stops working. It sends no screenshot.
- The service receives a copy of the screenshot (scaled to at most 1568 pixels on its long side, without the original's metadata) and its recognized text, under your account and the provider's terms. Bank screenshots can show names, balances and account numbers.
- Replies are treated like on-device suggestions: the same amount, currency, date and duplicate checks apply, and automatic saving follows the same opt-in and eligibility rules.
- Keys are stored in this iPhone's Keychain (this device only), never in preferences. Requests don't use the on-disk URL cache, and errors saved with a draft never include the server's text.

## Notifications and privacy

Captured expenses receive in-app Added feedback; pending items appear in Needs review. Settings includes optional setup guidance and official Apple links for iOS 27 notification automations and Wallet transaction triggers. **Automatic bank-notification intake and transaction detection are not implemented.** Do not pass notification text to the image-import action. Notifications may describe income, failed payments, refunds or duplicates.

MoneyFinder's only notifications are reminders that a planned payment is due. You choose one on each plan in Planning, and it is scheduled on the device; it shows the plan's name and amount. MoneyFinder doesn't send daily reminders to log spending, and reminders don't detect transactions. iOS keeps at most 64 pending notifications per app, so MoneyFinder schedules the soonest 64 and refreshes them whenever you open it. Notification permissions remain controlled by iOS.

All expense data stays on device using SwiftData and private draft storage. There is no sign-in, backend, analytics or cloud sync. Backups go only where you choose: this iPhone, a file you export, or a folder you link. A folder in iCloud Drive syncs through your iCloud account. The only screenshots that leave the phone are those sent to an AI service you added, and only while Apple Intelligence is unavailable.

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

DEBUG UI tests require -uiTesting and a valid MONEYFINDER_UI_SESSION UUID. Expense/draft storage and capture preferences are isolated by session. Add -testOnboarding to exercise first-use setup; other UI tests bypass the initial wizard. Synthetic intake invokes the real App Intent. Add -SimulateNoAppleIntelligence YES to exercise the AI services path on a simulator or iPhone that has Apple Intelligence; UI tests answer it from a local synthetic server. These helpers are excluded from Release builds. The Photos-selection test requires an explicitly seeded synthetic library; it must not select a personal image on an unseeded phone.

See [SIMULATOR_QA.md](SIMULATOR_QA.md) for exact device checks, historical simulator evidence, and remaining hardware limits. Back Tap gesture timing, first-use execution permission, and locked/background delivery require separate hardware validation. Passing an App Intent fixture does not prove every OS capture condition.

Shortcut source, signed workflow and publication instructions: [Shortcuts/README.md](Shortcuts/README.md).
