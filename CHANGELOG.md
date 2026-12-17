# Changelog

All notable changes to **Phone Link for Mac** are documented in this file.

## [1.0.0] - 2026-12-17
### Release Highlights
- **Dual-Transport (Wi-Fi + Bluetooth RFCOMM Fallback)**: Connects over local Wi-Fi (TCP `48721–48724` with Bonjour discovery) and automatically falls back to Bluetooth RFCOMM (`IOBluetooth` / `BluetoothSocket`) when Mac & Phone are on different networks.
- **Smooth 60 FPS Pro UI (macOS + Android)**: Crisp dark slate + color-coded UI, single-window Mac scene with persistent tab state, and Overview Hub.
- **Dynamic Portrait & Landscape Screen Mirroring + Touch Control**: Live `MediaProjection` casting with automatic rotation resizing and `AccessibilityService` tap/swipe/Back/Home/Recents control.
- **Audio Streaming + Headphone Hot-Swap**: Stream phone media/app audio to Mac speakers/headphones (screen-cast or audio-only mode) with `AVAudioEngineConfigurationChange` headphone hot-swap, plus Dialer, Call Controls, and Mac Mic bridge.
- **Auto-OTP Copier, SMS Inbox, File Explorer, Photos, Focus Sync & Find My Phone**: Full continuity suite with zero cloud servers.
