# Publishing Pocket Paper

How to ship a release to Google Play and the App Store.
App ID on every platform: `com.simlina.pocketpaper`.

## Release checklist

1. Bump `version:` in `pubspec.yaml` (`1.0.0+1` is name `1.0.0`, build `1`).
   Every upload needs a higher build number.
2. Run `dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test`.
3. Build and upload each store (below).
4. Tag the commit: `git tag v1.0.0 && git push --tags`.

## Google Play

### One-time setup

1. Create an upload keystore.
   Keep it and its passwords somewhere safe and backed up; never commit it.

   ```bash
   keytool -genkey -v -keystore ~/pocket-paper-upload.jks \
     -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```

2. Create `android/key.properties` (already git-ignored):

   ```properties
   storePassword=...
   keyPassword=...
   keyAlias=upload
   storeFile=/Users/you/pocket-paper-upload.jks
   ```

   Without this file a release build is signed with the debug key and Play will reject it.

3. In [Play Console](https://play.google.com/console) create the app, accept Play App Signing, and complete:
   - **Privacy policy URL**: `https://github.com/pratyushharsh/pocket-paper/blob/main/PRIVACY.md` (the repo must be public).
   - **Data safety**: no data collected, no data shared.
   - **Ads**: no ads.
   - **Content rating** questionnaire: utility app, nothing sensitive.
   - **Target audience**: 18 and over.
   - **App category**: Tools.

   Personal developer accounts created after November 2023 must run a closed test with at least 12 testers for 14 days before production access is granted.

### Each release

```bash
flutter build appbundle --release
# upload build/app/outputs/bundle/release/app-release.aab
```

## App Store (iOS)

### One-time setup

1. In the [Apple Developer portal](https://developer.apple.com/account) register the App ID `com.simlina.pocketpaper`.
   No extra capabilities are needed.
2. In [App Store Connect](https://appstoreconnect.apple.com) create the app with that bundle ID.
3. Fill in:
   - **Privacy policy URL**: as above.
   - **App privacy**: Data not collected.
   - **Category**: Developer Tools (secondary: Business).
   - **Age rating**: 4+.
   - **Export compliance** is already answered in `Info.plist` (`ITSAppUsesNonExemptEncryption = false`).

### Each release

```bash
flutter build ipa --release
# upload build/ios/ipa/*.ipa with Transporter, or open
# build/ios/archive/Runner.xcarchive in Xcode and Distribute App
```

### Notes for App Review

Paste this into "App Review Information > Notes".
Reviewers cannot test a network printer without instructions, and a missing explanation is the most likely cause of a rejection.

> Pocket Paper is a developer tool that emulates a network receipt printer.
> It needs the Local Network permission to receive print jobs from other devices on the same Wi-Fi.
> To test: open the app, note the address shown under "Printer 1" (for example 192.168.1.20:9100), then from a Mac on the same network run:
> `printf 'Hello from App Review\n\n\n\x1dV\x00' | nc 192.168.1.20 9100`
> The text appears on the paper roll in the app.
> The app has no account, collects no data and makes no internet connections.

### Known review risks

- **Laser / A4 printer type** is experimental and does not accept AirPrint jobs yet.
  Hide it or finish it before submitting; an option that does nothing can be rejected under guideline 2.1 (app completeness).
- **Third-party printer names** (EPSON TM models, HP, Brother, Canon and others in the model picker) can draw a guideline 5.2.1 question.
  The EPSON model string is functional (drivers match on it), which is a fair answer; the laser brand list is not needed while that printer type is experimental.
- **Background use**: iOS suspends the app shortly after it leaves the foreground, so say so in the description rather than promise always-on printing.

## macOS (optional)

The macOS target is sandboxed with network client and server entitlements and builds as `Pocket Paper.app`.
For the Mac App Store, create a macOS app record with the same bundle ID and run `flutter build macos --release`, then archive in Xcode.

## Store listing text

**Name**: Pocket Paper - Virtual Receipt Printer

**Short description (Play, 80 characters max)**

> A virtual ESC/POS receipt printer. See every print job on screen, no paper.

**Subtitle (App Store, 30 characters max)**

> Virtual ESC/POS receipt printer

**Keywords (App Store, 100 characters max)**

> escpos,receipt,printer,pos,emulator,thermal,virtual,test,debug,developer,network,9100

**Full description**

> Pocket Paper turns your phone, tablet or computer into a network receipt printer.
>
> Point your point-of-sale app at it the same way you would a real thermal printer, and every receipt appears on screen instead of on paper.
>
> Built for developers, testers and anyone demoing a POS:
>
> - Works as a standard network printer on port 9100
> - Found automatically by POS apps that scan the network (Bonjour / mDNS and Epson discovery)
> - Renders text styles, images, barcodes, QR codes and paper cuts
> - Run several virtual printers at once, each on its own port
> - Hex view shows every byte your POS sent
> - Fully offline: no account, no ads, no tracking, nothing leaves your device
>
> Pocket Paper is free and open source.
> Source code: https://github.com/pratyushharsh/pocket-paper
>
> The app must be open and on the same Wi-Fi network as your POS to receive print jobs.
> Pocket Paper is an independent project and is not affiliated with any printer manufacturer.

## Screenshots

Stores need phone screenshots taken from the mobile build, not the desktop ones in `docs/screenshots/`.

- Play: at least 2 phone screenshots, plus a 512 x 512 icon and a 1024 x 500 feature graphic.
- App Store: 6.9 inch iPhone screenshots (1320 x 2868), and 13 inch iPad screenshots if iPad is supported.

Run the app on a simulator, send `python3 tools/send_demo_receipt.py <ip> 9100`, and capture with `xcrun simctl io booted screenshot shot.png` or `adb exec-out screencap -p > shot.png`.
