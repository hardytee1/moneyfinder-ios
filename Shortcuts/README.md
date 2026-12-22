# Capture Spending installer

The app's **Add Capture Shortcut** button opens this published Apple installer:

https://www.icloud.com/shortcuts/a4aa90e7a46c41c08c73f8e4c41e4473

The user confirms **Add Shortcut** in Apple's Shortcuts app. The workflow already contains exactly two connected actions:

1. Take Screenshot.
2. MoneyFinder's Import Screenshot intent, using the first action's image output.

After adding it, the user chooses Capture Spending in Settings → Accessibility → Touch → Back Tap → Double Tap. Installing the shortcut does not change that system assignment automatically.

`CaptureSpending.plist` is the readable source exported from the published iCloud record. `Capture Spending.shortcut` is Apple's signed downloadable copy. Neither contains a user's screenshots, financial data, credentials, or device identifier. The source targets the app's current bundle identifier, `com.sienta01.MoneyFinder`, and `ImportScreenshotIntent`.

## Updating the workflow

If the bundle identifier, intent identifier, or workflow changes, re-sign the edited source, which also publishes a new iCloud link. Update `CaptureShortcut.installationURL` in `ShortcutInstallerView.swift` and re-test installation on a device with MoneyFinder installed. Renaming the file does not update the app/intent identifiers inside it.

The signing CLI expects a `.shortcut` input extension, even for a readable XML plist. The input's file name becomes the shortcut's name, so keep it as `Capture Spending`:

```sh
mkdir -p /tmp/unsigned
cp Shortcuts/CaptureSpending.plist '/tmp/unsigned/Capture Spending.shortcut'
shortcuts sign --mode anyone \
  --input '/tmp/unsigned/Capture Spending.shortcut' \
  --output 'Shortcuts/Capture Spending.shortcut'
```

With `--mode anyone`, signing uploads the shortcut to Apple and creates a new public iCloud record each time, so sign only when you mean to publish. Earlier links keep their old contents. The new link is `https://www.icloud.com/shortcuts/` followed by the record ID, which is the common name (CN) of the signed file's first certificate. Print it with:

```sh
python3 -c 'import plistlib, struct, sys; b = open(sys.argv[1], "rb").read(); n = struct.unpack("<I", b[8:12])[0]; sys.stdout.buffer.write(plistlib.loads(b[12:12 + n])["SigningCertificateChain"][0])' \
  'Shortcuts/Capture Spending.shortcut' | openssl x509 -inform DER -noout -subject
```

Keep the published installer and readable source in sync. Internet access is required to fetch the installer; importing an expense does not upload the screenshot to iCloud.
