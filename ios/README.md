# WHOOP-KILLER native iOS app

This Xcode project opens the existing WHOOP-KILLER dashboard inside a native iPhone app and adds a native Core Bluetooth bridge. The app does not require Bluefy.

## Install on your iPhone
1. On your Mac, open `ios/WHOOP-KILLER.xcodeproj` in Xcode.
2. Connect your iPhone to the Mac and select it as the run destination.
3. Open the WHOOP-KILLER target's Signing & Capabilities tab.
4. Select your Apple ID under Team. If prompted, use a unique bundle identifier.
5. Press Run and accept the Bluetooth permission prompt.
6. In the app, open Profile and tap the WHOOP connection row.

## What this starter currently does
- Loads the existing hosted WHOOP-KILLER dashboard in a native app shell.
- Receives the dashboard's Bluetooth connect request through a native WebKit message bridge.
- Scans for devices whose advertised name contains WHOOP.
- Attempts the standard Bluetooth Heart Rate Service (0x180D) and Measurement characteristic (0x2A37).
- Sends standard heart-rate measurements back to the dashboard when the device exposes them.

## Important limitations
This is not yet a complete WHOOP protocol integration. WHOOP may not advertise the standard Heart Rate Service, and this code does not implement WHOOP-specific pairing, authentication, proprietary service decoding, or all-day background collection. A successful build or app install does not prove that the band exposes those measurements. These points must be tested with the actual WHOOP band. No health data is fabricated.

The existing Supabase account and dashboard remain hosted in the web project; this native shell loads that dashboard and does not replace its backend.
