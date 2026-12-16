# Phone Link for Mac

**Admin / Author:** Satyam Kumar  
**Latest Release:** [v2.2.0 (macOS DMG + Android APK)](https://github.com/Satyamjha108/phone-link-mac/releases/tag/v2.2.0)

Connect your **Android phone** to your **Mac** over local Wi-Fi—with **zero cloud servers**, **zero telemetry**, and a native **macOS Liquid Glass** interface.

## Features

- **Real-Time Notifications & Privacy Lock**: Mirror WhatsApp, Google Messages, Gmail, and all Android notifications to your Mac menu bar and dashboard; toggle **Privacy Lock** to hide previews.
- **Android Screen Mirroring & Remote Touch Control**: Cast your live Android screen (`MediaProjection`) to Mac and click, swipe, or press **Back / Home / Recents** directly from Mac.
- **Phone Dialer, Call Controls & Live Audio**: Dial numbers or contacts from Mac (`TelecomManager.placeCall`), **Answer / Decline / Mute / End** calls, and route two-way call audio through your Mac mic & speakers.
- **SMS / Google Messages Inbox**: Full two-pane conversation threads with contact name resolution, real-time incoming SMS, and instant replies from Mac.
- **Phone File Explorer**: Browse your Android storage folders (`Downloads`, `DCIM`, `Documents`, etc.) from Mac, download any file to `~/Downloads/PhoneLink/`, or drag-and-drop upload files to your phone.
- **Phone Photos & Gallery Sync**: Browse thumbnails from your phone's Gallery / Google Photos and download full-resolution images to your Mac.
- **Contacts, Shared Clipboard, Find My Phone & Media Remote**: Sync contacts, share clipboard text, ring your phone loudly to find it, and control media playback/volume.

## Downloads

- **macOS (`PhoneLinkMac.dmg`)**: [Download from Releases](https://github.com/Satyamjha108/phone-link-mac/releases/latest)
- **Android (`PhoneLinkCompanion.apk`)**: [Download from Releases](https://github.com/Satyamjha108/phone-link-mac/releases/latest)

## Architecture

- `macos-app/` — Native **Swift / SwiftUI** macOS app (`Network.framework`, `AVAudioEngine`, `UserNotifications`, `IOBluetooth`).
- `android-app/` — Native **Kotlin** Android companion (`NotificationListenerService`, `MediaProjection`, `AccessibilityService`, `TelecomManager`, `MediaStore`, `SmsManager`).
- `docs/PROTOCOL.md` — Local TCP wire protocol (`48721` control, `48722` audio, `48723` files, `48724` screen mirror).
