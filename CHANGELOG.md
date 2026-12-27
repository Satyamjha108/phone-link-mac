# Changelog

All notable changes to **Phone Link for Mac** are documented in this file.

## [2.0.0] - 2026-12-27
### Security & Production-Readiness Release
- **CSPRNG Pairing PINs & Auth Hardening (macOS):** Replaced `Int.random` with `SecRandomCopyBytes` rejection-sampled 6-digit PIN generation, constant-time PIN/token comparison (`constantTimeEquals`), 5-attempt brute-force lockout (30s cooldown), and a 1 MiB receive buffer cap in `PhoneLinkServer.swift`.
- **Cross-Platform `SecureChannel v2` Primitives (macOS + Android + Windows):** Added matching AES-256-GCM + HKDF-SHA256 framed transport modules and X25519 ephemeral key agreement helpers (`SecureChannel.swift`, `SecureChannelV2.kt`, `secure_channel.rs`), fully unit-tested on macOS and Windows. Spec documented in `docs/SECURE_CHANNEL_V2.md`.
- **Android Compatibility & Lint:** Declared optional `android.hardware.telephony` and `android.hardware.camera` `<uses-feature android:required="false" />` tags in `AndroidManifest.xml`.
- **Docs & Legal Pages:** Added `docs/privacy.html`, `docs/terms.html`, and `PRODUCTION_READINESS.md`.
- **Release Automation:** Updated `build-windows.yml` to trigger on `v*` tags alongside macOS DMG and Android APK release builds.

## [1.0.0] - 2026-12-17
### Release Highlights
- **Dual-Transport (Wi-Fi + Bluetooth RFCOMM Fallback)**: Connects over local Wi-Fi (TCP `48721–48724` with Bonjour discovery) and automatically falls back to Bluetooth RFCOMM (`IOBluetooth` / `BluetoothSocket`) when Mac & Phone are on different networks.
- **Smooth 60 FPS Pro UI (macOS + Android)**: Crisp dark slate + color-coded UI, single-window Mac scene with persistent tab state, and Overview Hub.
- **Dynamic Portrait & Landscape Screen Mirroring + Touch Control**: Live `MediaProjection` casting with automatic rotation resizing and `AccessibilityService` tap/swipe/Back/Home/Recents control.
- **Audio Streaming + Headphone Hot-Swap**: Stream phone media/app audio to Mac speakers/headphones (screen-cast or audio-only mode) with `AVAudioEngineConfigurationChange` headphone hot-swap, plus Dialer, Call Controls, and Mac Mic bridge.
- **Auto-OTP Copier, SMS Inbox, File Explorer, Photos, Focus Sync & Find My Phone**: Full continuity suite with zero cloud servers.
