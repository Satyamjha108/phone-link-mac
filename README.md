<div align="center">
  <img src="assets/AppIcon-1024.png" alt="Phone Link for Mac Logo" width="110" />
  <h1>Phone Link for Mac</h1>
  <p><strong>Native Android-to-macOS continuity over local Wi-Fi, with zero cloud servers</strong></p>
  <p><a href="https://satyamkumar.me/phone-link-mac/"><strong>satyamkumar.me/phone-link-mac</strong></a></p>
  <p>Mirror Android notifications, cast and control your phone screen, answer/place calls with Mac mic and speakers, browse SMS and Google Messages, sync Gallery photos, and explore phone files, with zero cloud servers.</p>

  <p>
    <a href="https://github.com/Satyamjha108/phone-link-mac/releases/latest"><img src="https://img.shields.io/badge/v2.0.0-2E6FA3?style=flat-square&label=release&labelColor=11110E" alt="Latest Release v2.0.0" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/MIT-5F8F6D?style=flat-square&label=license&labelColor=11110E" alt="License: MIT" /></a>
    <a href="https://satyamkumar.me/"><img src="https://img.shields.io/badge/satyamkumar.me-11110E?style=flat-square&label=studio&labelColor=201F1A" alt="Studio" /></a>
    <a href="https://releaseszn.com/p/phone-link-mac?ref=badge">
      <img src="https://releaseszn.com/badge/phone-link-mac.svg" alt="releaseszn" />
    </a>
  </p>

  <p>
    <a href="https://github.com/Satyamjha108/phone-link-mac/releases/latest"><strong>⬇ Download DMG, APK &amp; EXE (v2.0.0)</strong></a> ·
    <a href="#quick-start--installation">Quick Start</a> ·
    <a href="#architecture">Architecture</a> ·
    <a href="docs/PROTOCOL.md">Wire Protocol</a>
  </p>
</div>

---

## Security, honestly

> **Now on `main` (macOS + Android 13+/API 33+):** `SecureChannel v2` (`protocol_version: 2`) negotiates ephemeral **X25519 + HKDF-SHA256** per-port keys during `pair_request` / `pair_ack` and encrypts **all subsequent traffic across TCP `48721-48724` with AES-256-GCM** (strictly increasing directional nonces, replay rejection, fail-closed framing). Swift `CryptoKit` and JVM/Kotlin `javax.crypto` vectors verified byte-for-byte.
>
> **Fallback / remaining:** Android 8-12 (API 26-32, no native `XDH`) and Bluetooth/BLE fallback transports stay plaintext v1. Windows wire activation, Keychain / `EncryptedSharedPreferences` token storage, and signed auto-update remain `PLANNED`.

| Port | Role | macOS + Android 13+ (`main`) | Fallback / Planned |
| :--- | :--- | :--- | :--- |
| `TCP 48721` | Control, notifications, SMS, contacts, clipboard, touch | **AES-256-GCM** (after `pair_ack`) | API 26-32 / BT v1 plaintext |
| `TCP 48722` | Two-way 16 kHz mono PCM call &amp; media audio bridge | **AES-256-GCM** (per-socket) | API 26-32 / BT v1 plaintext |
| `TCP 48723` | Binary file and full-res gallery photo transfer | **AES-256-GCM** (64 KiB chunks) | API 26-32 / BT v1 plaintext |
| `TCP 48724` | 22 FPS JPEG screen mirror stream (test rig, close range) | **AES-256-GCM** (per-frame) | API 26-32 / BT v1 plaintext |

**Remaining roadmap:** `SHIPPED` X25519 + HKDF-SHA256 + AES-256-GCM on macOS/Android 13+ (`main`, pending next tagged release) · `PLANNED` Windows wire handshake · `PLANNED` Keychain / EncryptedSharedPreferences · `PLANNED` Signed auto-update.

*(macOS DMG is ad-hoc signed. Developer ID notarization is an external dependency ($99/yr Apple Developer Program), tracked for future signed builds.)*

---

## Why Phone Link for Mac?

Windows has **Microsoft Phone Link**, and iPhone users have **Apple Continuity & iPhone Mirroring**, while connecting an **Android phone to macOS** over Wi-Fi usually takes fragmented tools. **Phone Link for Mac** unifies everything into a native **SwiftUI** macOS app and a lightweight **Kotlin** Android companion.

- **100% Local-First & Private**: No cloud relays, no accounts, no telemetry. Pairing uses a CSPRNG 6-digit PIN, constant-time auth checks, 5-attempt lockout, and persistent session tokens.
- **Experimental HFP**: Opt-in **Experimental Bluetooth Call Mode (HFP 1.7)** toggle under *Pair &amp; Privacy*.
- **Privacy Lock**: One-click toggle in the Mac sidebar blurs/hides notification and message previews during screen shares or meetings.

---

## Key Features

- **Real-Time Notification Mirroring**: Mirror WhatsApp, Google Messages, Gmail, and all Android notifications to macOS Notification Center, Menu Bar, and Dashboard, with two-way dismissal.
- **Live Android Screen Mirroring & Remote Touch Control**: Cast your Android screen (22 FPS over Wi-Fi on our test rig at close range to the router) via `MediaProjection` into a Mac phone frame and click, swipe, or trigger **Back / Home / Recents** from your Mac.
- **Phone Dialer, Call Controls & Two-Way Call Audio**: Dial numbers or synced contacts from Mac (`TelecomManager.placeCall`), **Answer / Decline / Mute / End** calls, and route live 16 kHz PCM call audio through your Mac's microphone and speakers.
- **SMS / Google Messages Inbox**: Full two-pane conversation threads with contact name resolution, real-time incoming SMS alerts, and instant replies from Mac.
- **Phone File Explorer & Seamless File Sharing**: Browse Android storage (`Downloads`, `DCIM`, `Documents`, etc.) directly from Mac, download any file to `~/Downloads/PhoneLink/`, or drag-and-drop upload files to your phone.
- **Phone Photos & Gallery Sync**: Browse thumbnails from your phone's Gallery / Google Photos (`MediaStore`) and download full-resolution images in one click.
- **Power Utilities**: Synced **Contacts**, **Shared Clipboard**, **Find My Phone** (ring loudly even on silent), and **Media Remote** (Play/Pause, Next, Previous, Volume).

---

## Visual Preview & Architecture

| macOS Review Dashboard | Android Companion (v2.0.0) |
| :---: | :---: |
| <img src="assets/screenshot-macos.jpg" alt="Phone Link for Mac Review Dashboard" width="620" /> | <img src="assets/screenshot-android.png" alt="Phone Link Android Companion App" width="220" /> |

### Architecture

```mermaid
flowchart LR
    subgraph Android["Android Companion (Kotlin · minSdk 26)"]
        NL["NotificationListenerService"]
        MP["MediaProjection + AccessibilityService"]
        TM["TelecomManager + AudioRecord/Track"]
        FS["MediaStore + FileExplorerRepo"]
    end

    subgraph Mac["Phone Link for Mac (SwiftUI · macOS 14+)"]
        UI["macOS Dashboard & MenuBarExtra"]
        AV["AVAudioEngine PCM Bridge"]
        SM["ScreenMirrorServer"]
        FT["FileTransferServer"]
    end

    Android <-->|"TCP 48721 · Control, SMS, Contacts, Clipboard (JSON)"| UI
    TM <-->|"TCP 48722 · 16kHz Mono PCM Call Audio"| AV
    FS <-->|"TCP 48723 · Binary File & Photo Transfer"| FT
    MP -->|"TCP 48724 · 22 FPS JPEG Screen Stream"| SM
    UI -->|"Touch / Nav Gestures (48721)"| MP
```

---

## Comparison: Phone Link for Mac vs. Alternatives

| Feature | Phone Link for Mac | KDE Connect | scrcpy |
| :--- | :---: | :---: | :---: |
| **Native macOS Dashboard (SwiftUI)** | ✅ Yes | ❌ Qt / Cross-platform | ❌ Raw SDL window |
| **100% Local Wi-Fi (Zero Cloud)** | ✅ Yes | ✅ Yes | ✅ USB / ADB TCP |
| **No ADB / Developer Mode Required** | ✅ Yes | ✅ Yes | ❌ Requires USB Debugging |
| **Real-Time Notifications + Privacy Lock** | ✅ Yes | ✅ Yes (no privacy lock) | ❌ No |
| **Two-Pane SMS / Google Messages Inbox** | ✅ Yes | ⚠️ Basic | ❌ No |
| **Dialer, Call Controls & Mac Mic/Speaker Audio** | ✅ Yes | ⚠️ Alerts only | ❌ No audio call bridge |
| **Screen Mirroring + Remote Touch Control** | ✅ Yes | ❌ No | ✅ Yes |
| **Phone File Explorer + Gallery Photo Sync** | ✅ Yes | ⚠️ SFTP mount | ❌ Drag-drop push only |

### Demo GIF

<p align="center">
  <img src="assets/demo.gif" alt="Phone Link for Mac Live Demo" width="320" />
</p>

---

## Permissions & Privacy

**Phone Link for Mac** runs 100% on your local Wi-Fi network (with optional Bluetooth fallback) with **zero cloud servers, zero accounts, and zero telemetry**.

- **macOS permissions**: Local Network (`_phonelink._tcp` / TCP `48721–48724`), Microphone (call bridge), and Bluetooth (fallback transport). macOS Accessibility is **not** required.
- **Android permissions**: Notification Access, Remote Control Accessibility Service (optional, for clicking/swiping from Mac), All Files Access (optional, for File Explorer), SMS, Calls, Contacts, Photos, and Audio.
- **Transport note**: Traffic after 6-digit PIN pairing is currently plaintext TCP on your local LAN, use only on trusted private Wi-Fi networks until TLS/AES-GCM encryption ships.

Read the full permission-to-source-file mapping, transport security model, and threat model in **[SECURITY.md](SECURITY.md)**.

---

## Quick Start & Installation

### 1. Install via Homebrew (Recommended on macOS)
```bash
brew install --cask satyamjha108/tap/phone-link-mac
```

Or download the prebuilt installers directly:

### 2. Download Prebuilt Installers & Verify Checksums
Download the latest **`PhoneLinkMac.dmg`**, **`PhoneLinkCompanion.apk`**, and **`SHA256SUMS.txt`** from:
👉 **[https://github.com/Satyamjha108/phone-link-mac/releases/latest](https://github.com/Satyamjha108/phone-link-mac/releases/latest)**

Verify integrity before installing:
```bash
shasum -a 256 -c SHA256SUMS.txt
# On Linux: sha256sum -c SHA256SUMS.txt
```

### 3. macOS Setup (macOS 14.0+ Sonoma or newer)
1. Open `PhoneLinkMac.dmg` and drag **Phone Link for Mac** into **Applications**.
2. Because the DMG is ad-hoc signed, if macOS Gatekeeper blocks the first launch, clear the quarantine attribute in Terminal (or right-click → **Open**):
   ```bash
   xattr -cr "/Applications/PhoneLinkMac.app"
   ```
3. Launch **Phone Link for Mac**, allow **Local Network** & **Microphone** permissions when prompted, and note your **Mac IP** and **6-digit PIN** in the **Pair & Privacy** tab.

### 4. Android Setup (Android 8.0+ / API 26+)
1. Install `PhoneLinkCompanion.apk` on your Android phone (allow installing from unknown sources if prompted).
2. Open **Phone Link for Mac** on your phone and complete the setup buttons:
   - **1. Enable Notification Access** → allow `Phone Link Notification Mirror`.
   - **2. Grant Calls, SMS, Contacts & Photos** → allow runtime permissions.
   - **3. Enable Remote Touch Control (Accessibility)** → enable `Phone Link Remote Control` (needed to click/swipe from Mac).
   - **4. Grant All Files Access (File Explorer)** → allow full storage browsing (Android 11+).
3. Enter your Mac's IP (or wait for automatic Bonjour discovery) + 6-digit PIN and tap **Connect to Mac**.

---

## Build from Source

### Prerequisites
- **macOS App**: macOS 14.0+, Swift 5.9+ / Xcode Command Line Tools (`macos-app/`)
- **Android App**: Android Studio or Gradle with JDK 17 & Android SDK 34 (`android-app/`)

### Build macOS `.app` & `.dmg`
```bash
bash scripts/build_dmg.sh
# Output: dist/PhoneLinkMac.app and dist/PhoneLinkMac.dmg
```

### Build Android `.apk`
```bash
cd android-app
gradle assembleDebug
# Output: android-app/app/build/outputs/apk/debug/app-debug.apk
```

### Test Locally Without an Android Device
Run the included Python simulator against the running Mac app:
```bash
python3 scripts/mock_phone.py --pin <6-DIGIT-PIN>
```

---

## Project Structure

- `macos-app/`, Swift Package (`PhoneLinkCore` + `PhoneLinkMac` SwiftUI app)
- `android-app/`, Kotlin Gradle project (`com.phonelink.mac`)
- `docs/PROTOCOL.md`, Wire protocol specification (`48721–48724`)
- `scripts/`, `build_dmg.sh` (macOS release packager) and `mock_phone.py` (simulator)
- `assets/`, App icons (`AppIcon.icns`, `AppIcon-1024.png`)

## License

MIT License. Copyright © 2026 **Satyam Kumar**. See [LICENSE](LICENSE).

---

More from the studio · [Mac Digital Wellbeing](https://github.com/Satyamjha108/mac-digital-wellbeing) · [Tare Suite](https://github.com/Satyamjha108/tare-mac) · [Phone Link for Mac](https://github.com/Satyamjha108/phone-link-mac) · [MacLink Hotspot](https://github.com/Satyamjha108/maclink-hotspot) · [satyamkumar.me](https://satyamkumar.me/)
