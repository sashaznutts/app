# WHOOP-KILLER native iOS app

This folder contains the native SwiftUI iPhone app. It is separate from the existing GitHub Pages website.

## Native features currently implemented
- Native SwiftUI sign-in and account creation using the existing Supabase Auth project.
- Session storage in the iOS Keychain.
- Native Today, Sleep, Recovery and Profile tabs.
- Reads the signed-in user's `profiles` and `health_records` rows from Supabase using the existing publishable key and the user's access token.
- Native Core Bluetooth scan and connection flow for devices exposing the standard Bluetooth Heart Rate Service (0x180D) and Measurement characteristic (0x2A37).
- No fabricated health metrics. Missing source data is shown as `--`.

## Build and run
1. Open `ios/WHOOP-KILLER.xcodeproj` in Xcode on a Mac.
2. Select the `WHOOP-KILLER` scheme.
3. In the app target's Signing & Capabilities, select your Apple Developer team. Keep the bundle identifier unique.
4. Select an iPhone simulator and press Run to test the UI.
5. To test Bluetooth, select a physical iPhone, connect it to the Mac, press Run and allow Bluetooth access.

The GitHub Actions workflow `.github/workflows/ios-build.yml` attempts an unsigned iOS Simulator build on each change to `ios/`.

## Important limitations before App Store release
- This is a native app, but it is an initial implementation and must pass a successful Xcode build and physical-device tests before release.
- The Bluetooth implementation supports the standard BLE Heart Rate Service only. WHOOP may use a private/proprietary protocol and may not expose that service. WHOOP-specific pairing, authentication and data decoding are not implemented or claimed to work.
- HealthKit permissions and data reading are not yet implemented.
- App Store submission still requires the owner's Apple Developer account, signing certificates/profiles, privacy disclosures, screenshots, and App Review approval.
- The existing hosted web app and Supabase project are not replaced by this native target.
