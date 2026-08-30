# MoneyFinder for iOS

A small, private food-and-drinks spending tracker built with SwiftUI.

## What it does

- Logs food-and-drinks spending with only an amount and date.
- Uses one dashboard for weekly or monthly totals.
- Lets you move between weeks or months and review the entries in the selected period.
- Lets you edit or delete an entry when something needs correcting.
- Offers an optional daily local reminder at 8:00 PM.
- Stores all data on the device with SwiftData. There is no account, backend, analytics, or cloud sync.

The MVP intentionally treats food and drinks as one spending type and has no sign-in flow.

## Run it

1. Open `MoneyFinder.xcodeproj` in Xcode.
2. Select the `MoneyFinder` scheme and an iPhone simulator.
3. Press **Run**.

The project targets iOS 17 or later. For a physical iPhone, choose your development team and replace the example bundle identifier in the target’s Signing & Capabilities settings.

If command-line tools are currently selected instead of Xcode, run builds with a session-scoped developer path:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild \
  -project MoneyFinder.xcodeproj \
  -scheme MoneyFinder \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test
```

## Project layout

- `Models`: the SwiftData expense model and integer-minor-unit currency handling.
- `Services`: weekly/monthly period aggregation and fixed-time local reminder scheduling.
- `Views`: the dashboard, amount-and-date entry form, spending rows, period summary, and reminder control.
- `MoneyFinderTests`: currency, period-boundary, reminder-component, and persistence tests.

The Debug build also supports `-seedSampleData` and `-showAddExpense` launch arguments for visual QA. These paths are excluded from Release builds.
