# Phone Link for Mac

Connect your **Android phone** to your **Mac** over local Wi-Fi to mirror all phone notifications, see incoming/missed calls with caller names, check battery/charging status, and send SMS replies—without getting up to check your charging phone.

## Project Structure

- `macos-app/` — Native **Swift / SwiftUI** macOS Menu Bar & Dashboard app (`PhoneLinkMac`).
- `android-app/` — Native **Kotlin** Android companion app (`PhoneLinkCompanion`) with `NotificationListenerService`, `TelephonyManager` call state tracking, `SmsManager` replies, and `NsdManager` Bonjour discovery.
- `docs/PROTOCOL.md` — Newline-delimited JSON-over-TCP wire protocol specification.
- `scripts/mock_phone.py` — Python simulator to test the macOS app immediately without an Android device.

## Quick Start (macOS App)

1. Build and run the macOS app:
   ```bash
   cd macos-app
   swift run PhoneLinkMac
   ```
2. Open the **Pair Phone** tab (or check the menu bar icon) to see your **Mac IP**, **Port (48721)**, **QR Code**, and **6-digit Pairing PIN**.

## Quick Test with Mock Phone Simulator

In a second terminal (while `PhoneLinkMac` is running):
```bash
python3 scripts/mock_phone.py --pin <6-DIGIT-PIN>
```
You will immediately see the simulated phone connect, show battery/charging status, pop a WhatsApp notification, and trigger an incoming call banner.

## Android Companion Setup

1. Open `android-app/` in **Android Studio** (or build with Gradle) and install it on your Android phone.
2. Open **Phone Link Companion** on your phone:
   - Tap **1. Enable Notification Access** and allow `Phone Link Notification Mirror`.
   - Tap **2. Grant Phone, Contacts & SMS Permissions**.
   - Enter your Mac's IP (auto-discovered via Bonjour if on the same Wi-Fi) and the 6-digit PIN from the Mac app, then tap **Connect to Mac**.
