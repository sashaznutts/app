# WHOOP-KILLER native NOOP companion

This repository's current production app is a browser app (GitHub Pages). NOOP is a separate native iOS application written in Swift and uses CoreBluetooth. It cannot run inside the website or be loaded as a JavaScript package.

This companion build uses the preserved NOOP source repository:
https://github.com/lionel-faber/noop

## What this integration provides

- A reproducible GitHub Actions build of NOOP's native iOS app target.
- NOOP's existing WHOOP Bluetooth, decoding, local history, and analytics implementation.
- A practical data hand-off into WHOOP-KILLER using NOOP's exports and the existing WHOOP-KILLER CSV import.

## What it does not provide yet

- NOOP is installed as a separate iPhone app, not embedded inside the WHOOP-KILLER website.
- There is no automatic live Bluetooth-to-Supabase bridge in this change.
- A successful CI build does not prove Bluetooth pairing or historical backfill on a physical iPhone. Those require an actual strap and on-device testing.

## Build

Push this workflow or run it manually from the Actions tab:
**Build NOOP iOS companion**.

The workflow checks out the NOOP source, generates its Xcode project, builds the `NOOPiOS` scheme without signing, and packages the app as an unsigned IPA artifact. Install an unsigned IPA using AltStore or SideStore with your own Apple ID. A free Apple ID requires periodic re-signing.

## Use with WHOOP-KILLER

1. Install and pair your strap in NOOP.
2. Export your data from NOOP in a format supported by WHOOP-KILLER.
3. Open WHOOP-KILLER and import the exported CSV/history file using its existing data import flow.

## License and attribution

NOOP source code is licensed under PolyForm Noncommercial 1.0.0. This workflow downloads and builds that upstream source; it does not relicense it. The upstream source and its required copyright notice are preserved in the downloaded source checkout. This integration is suitable only for permitted non-commercial/personal use unless separate permission is obtained.

Upstream status: the selected repository describes itself as a continuity mirror and does not promise future updates. Verify its status before relying on it for long-term use.
