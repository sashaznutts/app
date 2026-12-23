# WHOOP-KILLER native iOS starter

This folder contains the first native iOS companion project. It uses SwiftUI and Core Bluetooth, so it can scan and connect directly from an installed iPhone app without Bluefy.

## Open in Xcode
1. Open `WHOOP-KILLER.xcodeproj` in Xcode.
2. Select the WHOOP-KILLER target and your iPhone.
3. In Signing & Capabilities, select your Personal Team.
4. Change the bundle identifier if Xcode says it is already in use.
5. Press Run and approve Bluetooth permission.

## Current scope
- Native Bluetooth scan and connection.
- Service and characteristic discovery.
- Read/notify subscription for characteristics that advertise those capabilities.
- No simulated health metrics.

## Important limitation
This is a Bluetooth foundation, not a completed WHOOP protocol implementation. The app displays discovered UUIDs and raw characteristic bytes; it does not claim that these are decoded WHOOP metrics. WHOOP-specific decoding, pairing/authentication, reconnect behavior, background testing, and migration of the existing Supabase dashboard still need implementation and testing with the actual band.