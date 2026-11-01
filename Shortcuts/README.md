# Capture Spending installer

The app's **Add Capture Shortcut** button opens this published Apple installer:

https://www.icloud.com/shortcuts/6f7d66c637fa4709a4bf664d447fcd75

The user confirms **Add Shortcut** in Apple's Shortcuts app. The workflow already contains exactly two connected actions:

1. Take Screenshot.
2. MoneyFinder's Import Screenshot intent, using the first action's image output.

After adding it, the user chooses Capture Spending in Settings → Accessibility → Touch → Back Tap → Double Tap. Installing the shortcut does not change that system assignment automatically.

`CaptureSpending.plist` is the readable source exported from the published iCloud record. `Capture Spending.shortcut` is Apple's signed downloadable copy. Neither contains a user's screenshots, financial data, credentials, or device identifier. The source targets the app's current bundle identifier, `com.example.MoneyFinder`, and `ImportScreenshotIntent`.

## Updating the workflow

If the bundle identifier, intent identifier, or workflow changes, re-sign the edited source, import it into Shortcuts, and publish a new iCloud link. Update `CaptureShortcut.installationURL` in `ShortcutInstallerView.swift` and re-test installation on a device with MoneyFinder installed. Renaming the file does not update the app/intent identifiers inside it.

The signing CLI expects a `.shortcut` input extension, even for a readable XML plist:

```sh
cp Shortcuts/CaptureSpending.plist /tmp/CaptureSpending-unsigned.shortcut
shortcuts sign --mode anyone \
  --input /tmp/CaptureSpending-unsigned.shortcut \
  --output 'Shortcuts/Capture Spending.shortcut'
```

Re-signing a local file does not update the published iCloud snapshot. Keep the published installer and readable source in sync. Internet access is required to fetch the installer; importing an expense does not upload the screenshot to iCloud.
