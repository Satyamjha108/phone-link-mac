# Launch & Backlink Kit — Phone Link for Mac

Direct links to include everywhere:
- **Landing Page**: https://satyamjha108.github.io/phone-link-mac/
- **GitHub Repo**: https://github.com/Satyamjha108/phone-link-mac
- **Downloads (DMG + APK)**: https://github.com/Satyamjha108/phone-link-mac/releases/latest

---

## 1. Reddit Post — `r/macapps`

**Title:** I built a native SwiftUI "Phone Link for Mac" for Android — 100% local Wi-Fi, Liquid Glass UI, zero cloud, no ADB required

**Body:**
When I switched from Windows to Mac, the one thing I missed was Microsoft Phone Link—just seeing who's texting or calling while my Android phone is charging across the room.

I tried existing tools, but wanted a **native macOS SwiftUI app** with a clean Liquid Glass UI and zero cloud servers or ADB setup. So I built **Phone Link for Mac** (MIT open source):

- **Real-time Notifications + Privacy Lock**: Mirrors WhatsApp, Google Messages, Gmail, etc. to macOS Notification Center & Menu Bar, with a one-click Privacy Lock to hide previews during screen shares.
- **Live Screen Mirroring & Remote Control**: Casts your Android screen over Wi-Fi (~22 FPS) and lets you click, swipe, and hit Back/Home/Recents from Mac.
- **Dialer, Call Controls & Two-Way Audio**: Dial from Mac, Answer/Decline/End calls, and talk through your Mac mic/speakers.
- **SMS Inbox, File Explorer & Photos**: Browse full SMS threads, explore Android storage folders (`Downloads`, `DCIM`, `Documents`), and drag-and-drop files.
- **Extras**: Shared Clipboard, Find My Phone (ring loudly), and Media Remote.

100% local Wi-Fi (Bonjour discovery + 6-digit PIN). Both the prebuilt **`.dmg`** (macOS 14+) and **`.apk`** (Android 8+) are available to download.

- Landing Page: https://satyamjha108.github.io/phone-link-mac/
- GitHub & Releases: https://github.com/Satyamjha108/phone-link-mac

Would love feedback from fellow Mac + Android users!

---

## 2. Reddit Post — `r/Android`

**Title:** [DEV] Open-source Mac + Android continuity app: Screen Mirroring (Android 14+ MediaProjection), Call Audio on Mac Mic/Speakers, SMS & File Explorer over Wi-Fi

**Body:**
Hey r/Android! I built a native **Phone Link for Mac** companion app in Kotlin + SwiftUI so Android users on macOS get the same seamless continuity experience without any cloud relay or USB/ADB debugging.

**Highlights on the Android side:**
- **Screen Mirroring + Touch Control**: Uses `MediaProjection` (with Android 14+/HyperOS `MediaProjection.Callback` support) + `AccessibilityService` (`dispatchGesture`) so you can cast and control your phone from Mac over Wi-Fi.
- **Calling & Two-Way Audio**: Places calls from Mac via `TelecomManager.placeCall()` (works cleanly in the background on Android 10+) and streams 16 kHz PCM audio to/from your Mac's `AVAudioEngine`.
- **Full File Explorer & Gallery Sync**: Browse internal storage from Mac, download any file to `~/Downloads/PhoneLink/`, or push files to your phone.
- **SMS Inbox & Notifications**: Syncs `Telephony.Sms` threads + `NotificationListenerService` alerts in real time.

No accounts, no telemetry—everything stays on your local Wi-Fi.

- Project Site: https://satyamjha108.github.io/phone-link-mac/
- Source & APK (`v2.2.0`): https://github.com/Satyamjha108/phone-link-mac

---

## 3. Hacker News — `Show HN`

**Title:** Show HN: Phone Link for Mac – Native SwiftUI + Kotlin Android continuity over local TCP

**First Comment:**
Hi HN! I built Phone Link for Mac (MIT) because I wanted a native macOS equivalent to Microsoft Phone Link for Android without cloud relays or ADB/USB cables.

**Architecture (4 dedicated local TCP ports, Bonjour `_phonelink._tcp.` discovery):**
- **TCP 48721 (Control & Sync)**: Newline-delimited JSON for 6-digit PIN + token auth, `NotificationListenerService` events, `Telephony.Sms` history/replies, contacts, clipboard, `TelecomManager` call actions, and normalized `(x, y)` touch/swipe events.
- **TCP 48722 (Call Audio)**: Full-duplex 16 kHz, 16-bit mono PCM bridging macOS `AVAudioEngine` (`inputNode` + `AVAudioPlayerNode`) and Android `AudioRecord` / `AudioTrack` (`MODE_IN_COMMUNICATION`).
- **TCP 48723 (File & Photo Transfer)**: Raw binary TCP stream for browsing Android directories (`FileExplorerRepo`), downloading files to `~/Downloads/PhoneLink/`, and drag-and-drop uploads.
- **TCP 48724 (Screen Mirror)**: `TCP_NODELAY` length-prefixed JPEG frames from `MediaProjection` + `ImageReader` (~22 FPS, 480px width) paired with an Android `AccessibilityService` for remote tap/swipe/nav dispatch.

macOS app is built with SwiftUI + `Network.framework` (`macOS 14+`); Android companion is Kotlin (`minSdk 26`).

- Live overview: https://satyamjha108.github.io/phone-link-mac/
- Repo & prebuilt DMG/APK: https://github.com/Satyamjha108/phone-link-mac

---

## 4. Dev.to / Hashnode Technical Blog Post

**Title:** How I Built a Native Microsoft Phone Link Alternative for macOS & Android Using SwiftUI, Kotlin, and Raw TCP Sockets

Moving from Windows to macOS while using an Android phone leaves an obvious gap: Windows has **Microsoft Phone Link**, and iPhone users have **Apple Continuity**, but Android + Mac users are left without a native, unified bridge. I wanted a single app where I could see notifications, answer calls, reply to Google Messages, cast my phone screen, and browse phone files over Wi-Fi—with zero cloud servers and zero ADB setup.

### Choosing Raw TCP Sockets + Bonjour Over Cloud Relays
Instead of routing personal notifications and SMS messages through a backend server, I used Apple's `Network.framework` (`NWListener`) advertising `_phonelink._tcp.` via Bonjour, and Android's `NsdManager` for zero-config discovery on the same LAN. Pairing uses a 6-digit PIN that issues a persistent `session_token` for automatic reconnects.

To keep video, audio, and file transfers from blocking lightweight JSON messages, I split the transport across four dedicated TCP ports:
1. **Port `48721` (Control Plane)**: Newline-delimited JSON messages for notifications, SMS history, contacts, clipboard sync, dialer commands, and remote touch coordinates.
2. **Port `48722` (Full-Duplex Call Audio)**: Raw 16 kHz, 16-bit mono PCM frames (`640` bytes / 20 ms) connecting macOS `AVAudioEngine` to Android's `AudioRecord` and `AudioTrack` in `MODE_IN_COMMUNICATION`.
3. **Port `48723` (File Explorer & Binary Transfer)**: A JSON header line followed by raw binary bytes so large files and full-resolution photos stream directly to `~/Downloads/PhoneLink/` or Android's `Downloads/PhoneLink/`.
4. **Port `48724` (Screen Mirroring)**: Length-prefixed JPEG frames with `TCP_NODELAY` enabled to minimize Nagle buffering latency.

### Navigating Android 14+ Realities
Building on modern Android (`targetSdk 34`) surfaced several real-world edge cases that are easy to miss in emulators:
- **MediaProjection Callback Requirement**: On Android 14+ (and OEM skins like Xiaomi HyperOS), calling `MediaProjection.createVirtualDisplay()` without first calling `registerCallback()` throws an `IllegalStateException`. Registering a `MediaProjection.Callback` on a background `HandlerThread` solved silent casting failures immediately.
- **Background Call Initiation**: Android 10+ restricts starting Activities from background services, so `Intent.ACTION_CALL` fails silently when initiated from a Mac. Using `TelecomManager.placeCall()` with `CALL_PHONE` permission places outbound calls reliably from the background.
- **BroadcastReceiver Export Flags**: Android 14 requires `ContextCompat.RECEIVER_EXPORTED` when dynamically registering receivers for `PHONE_STATE` and `SMS_RECEIVED`.

### Native macOS Liquid Glass UI
On the Mac side, `PhoneLinkCore` isolates all networking and state from `PhoneLinkMac` (SwiftUI). Using `.ultraThinMaterial`, a Menu Bar popover (`MenuBarExtra`), and a `DashboardUIState` `@StateObject` hoisted to the `App` root ensures background battery updates never reset the active tab.

You can download the prebuilt macOS `.dmg` and Android `.apk` or explore the source code on GitHub:
- **Landing Page**: https://satyamjha108.github.io/phone-link-mac/
- **GitHub Repository**: https://github.com/Satyamjha108/phone-link-mac

---

## 5. Awesome Lists PR Snippets

### For `jaywcjlove/awesome-mac`
```markdown
* [Phone Link for Mac](https://github.com/Satyamjha108/phone-link-mac) - Native SwiftUI + Kotlin continuity app to mirror Android notifications, screen, calls, SMS, and files over local Wi-Fi. [![Open-Source Software](https://img.shields.io/badge/OSS-MIT-green.svg)](https://github.com/Satyamjha108/phone-link-mac)
```

### For `serhii-londar/open-source-mac-os-apps`
```markdown
- [Phone Link for Mac](https://github.com/Satyamjha108/phone-link-mac) - Native Microsoft Phone Link alternative for macOS & Android over local Wi-Fi with screen mirroring, call audio, SMS inbox, and file explorer. ([Landing Page](https://satyamjha108.github.io/phone-link-mac/))
```
