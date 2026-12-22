# Security Policy

## Supported Versions

| Version | Supported          |
| ------- | ------------------ |
| 1.0.x   | :white_check_mark: |
| < 1.0.0 | :x:                |

## Local-Only Data Flow Guarantees

**Phone Link for Mac** operates strictly over your local Wi-Fi network (with optional local Bluetooth fallback) with **zero cloud servers, zero user accounts, zero third-party analytics, and zero telemetry**:

- No notifications, SMS messages, contacts, photos, clipboard contents, audio streams, or files ever leave your local network.
- All discovery uses local Bonjour/mDNS (`_phonelink._tcp`) or direct LAN IP entry.
- Prebuilt releases ship with `SHA256SUMS.txt` so you can verify binary integrity before installing.

## Transport Security Model (TCP Ports `48721–48724`)

To be transparent with users and security reviewers, this is the exact current transport architecture verified in source:

| Port | Purpose | Protocol / Framing | Auth After Pairing | Encryption |
| :--- | :--- | :--- | :--- | :--- |
| `48721` | Control, pairing, notifications, SMS, contacts, clipboard, touch/nav commands | Newline-delimited JSON over `NWParameters.tcp` / `java.net.Socket` | `isAuthenticated` gate after 6-digit PIN or trusted UUID `session_token` | **Plaintext TCP (no TLS/AES-GCM yet)** |
| `48722` | Two-way 16 kHz PCM call audio & media audio | Raw PCM stream over `NWParameters.tcp` / `java.net.Socket` | **Paired-peer IP gate (`PeerGuard`, loopback allowed)** | **Plaintext TCP (no TLS/AES-GCM yet)** |
| `48723` | Binary file & photo transfer | Raw TCP via `FileTransferServer.swift` / `FileTransferClient.kt` | **Paired-peer IP gate (`PeerGuard`, loopback allowed)** | **Plaintext TCP (no TLS/AES-GCM yet)** |
| `48724` | Screen mirror JPEG stream | Raw TCP via `ScreenMirrorServer.swift` / `ScreenMirrorService.kt` | **Paired-peer IP gate (`PeerGuard`, loopback allowed)** | **Plaintext TCP (no TLS/AES-GCM yet)** |

### Pairing & Session Token Details
- **6-digit PIN generation**: Generated on macOS via `Int.random(in: 0...999_999)` in `macos-app/Sources/PhoneLinkCore/PhoneLinkServer.swift`.
- **Session token issuance & storage**: When a client supplies the matching PIN (or a previously trusted token), the Mac issues a `UUID().uuidString` session token and persists it in:
  - macOS: `UserDefaults.standard` under key `com.phonelink.mac.trustedTokens` (`PhoneLinkServer.swift`).
  - Android: `SharedPreferences` under key `session_token` (`PhoneLinkClient.kt`).
- **Bluetooth fallback**: Uses `IOBluetooth` / `CoreBluetooth` BLE GATT (`BluetoothServer.swift`, `BleGattServer.swift`, `BluetoothTransport.kt`, `BleGattTransport.kt`) with the same JSON pairing/session-token logic.

### Known Limitations & Hardening Roadmap
- **Unencrypted LAN traffic**: Because TCP ports `48721–48724` currently run without TLS or application-layer AEAD encryption, a passive observer on a shared/untrusted Wi-Fi network could sniff pairing PINs, session tokens, SMS messages, notifications, audio, or screen frames.
- **Secondary socket authentication**: Ports `48722–48724` enforce `PeerGuard` paired-peer IP matching (loopback allowed for local testing); full cryptographic session-token binding on every socket is still planned alongside TLS.
- **Planned upgrade**: Wrap all four TCP channels in **TLS 1.3** (with TOFU/pinned self-signed certificate exchanged during PIN pairing) or **AES-256-GCM** authenticated framing derived from the pairing secret, and require session token verification on every secondary port.

> **Recommendation**: Only use Phone Link for Mac on **trusted private Wi-Fi networks** (e.g., home LAN or phone hotspot), not public café/airport Wi-Fi, until TLS/AES-GCM transport encryption ships.

## Permission Justification Table

### Android Companion (`android-app/app/src/main/java/com/phonelink/mac/`)

| Permission / Service | Exact Source File(s) | Purpose |
| :--- | :--- | :--- |
| `AccessibilityService` (`BIND_ACCESSIBILITY_SERVICE`) | `PhoneRemoteAccessibilityService.kt`, invoked by `PhoneLinkClient.kt` | Dispatches remote tap, swipe, Back, Home, and Recents gestures when controlling the phone from Mac during screen mirroring. |
| `NotificationListenerService` (`BIND_NOTIFICATION_LISTENER_SERVICE`) | `PhoneNotificationListener.kt`, `RootHelper.kt` | Mirrors incoming Android notifications to macOS and syncs two-way dismissal. |
| `MANAGE_EXTERNAL_STORAGE` | `FileExplorerRepo.kt` (`Environment.getExternalStorageDirectory()`), `RootHelper.kt` | Enables full directory browsing and upload/download in the Phone File Explorer on Android 11+. |
| `READ_SMS` | `SmsRepository.kt`, `MainActivity.kt`, `RootHelper.kt` | Loads SMS/MMS conversation threads for the Mac Messages inbox. |
| `SEND_SMS` | `PhoneLinkClient.kt` (`SmsManager`), `MainActivity.kt`, `RootHelper.kt` | Sends SMS replies initiated from the Mac Messages view. |
| `CALL_PHONE` | `PhoneLinkClient.kt` (`TelecomManager.placeCall` / `Intent.ACTION_CALL`), `MainActivity.kt`, `RootHelper.kt` | Places outbound phone calls dialed from the Mac app. |
| `RECORD_AUDIO` | `CallAudioStreamer.kt`, `ScreenMirrorService.kt`, `MainActivity.kt`, `RootHelper.kt` | Captures call/media audio (`AudioRecord`) to stream to Mac speakers/headphones. |
| `READ_CONTACTS`, `READ_MEDIA_IMAGES`, `CAMERA`, `POST_NOTIFICATIONS`, `BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN` | `MainActivity.kt`, `ContactsAndPhotosRepo.kt`, `BleGattTransport.kt`, `BluetoothTransport.kt`, `RootHelper.kt` | Contact name resolution, gallery sync, document snap, foreground status notifications, and Bluetooth fallback pairing. |

### macOS App (`macos-app/Sources/` & `scripts/build_dmg.sh`)

| Permission / Entitlement Key | Exact Source File(s) | Purpose |
| :--- | :--- | :--- |
| Local Network (`NSLocalNetworkUsageDescription`, `_phonelink._tcp`) | `PhoneLinkServer.swift`, `CallAudioBridge.swift`, `FileTransferServer.swift`, `ScreenMirrorServer.swift` | Listens on TCP `48721–48724` and advertises Bonjour discovery on the local Wi-Fi LAN. |
| Microphone (`NSMicrophoneUsageDescription`) | `CallAudioBridge.swift` (`AVAudioEngine`) | Captures Mac microphone input to send upstream during active phone calls. |
| Bluetooth (`NSBluetoothAlwaysUsageDescription`) | `BluetoothServer.swift`, `BleGattServer.swift`, `CallAudioBridge.swift` | Provides Bluetooth Classic RFCOMM / BLE GATT fallback transport when Wi-Fi is unavailable. |
| macOS Accessibility (`AXIsProcessTrusted` / `CGEvent`) | **Not requested or used** | Remote touch control runs solely on the Android side (`PhoneRemoteAccessibilityService`). |

## Threat Model

- **In scope**:
  - Protecting user data from leaving the local network (zero cloud backend).
  - Preventing unauthorized devices from pairing without the on-screen 6-digit PIN (or trusted session token).
  - Supply-chain transparency via reproducible GitHub Actions builds and `SHA256SUMS.txt`.
- **Out of scope / residual risks (current v1.0.0)**:
  - Compromised devices or active MITM attackers on the same untrusted Wi-Fi LAN (plaintext TCP until TLS/AES-GCM is added).
  - Physical access to an already-unlocked Mac or Android device where the app's session tokens are stored.
  - Ad-hoc signed macOS DMG (Gatekeeper quarantine removal required until Apple Developer notarization is added).

## Reporting a Vulnerability

If you discover a security vulnerability, please **do not** open a public issue. Instead, report it privately via email at **Satyamjha8424@gmail.com** or through GitHub Security Advisories (**Security → Advisories → New draft security advisory**). You will receive an initial response within 48 hours.
