# Changelog

All notable changes to **Phone Link for Mac** are documented in this file.

## [2.2.0] - 2026-12-16
### Added
- **Phone File Explorer**: Browse Android internal storage (`Downloads`, `DCIM`, `Documents`, etc.) directly from Mac (`File Explorer` tab), download any file to `~/Downloads/PhoneLink/`, and upload files from Mac (`FileExplorerRepo.kt`, `MANAGE_EXTERNAL_STORAGE`).
- **Pro Admin UI**: Added `SK` Admin Profile badge (`Satyam Kumar • Admin`) to both the macOS Liquid Glass sidebar and the Android companion header card.

## [2.1.1] - 2026-12-16
### Fixed
- **Android 14+ / HyperOS Screen Casting**: Registered `MediaProjection.Callback` before `createVirtualDisplay()` and enabled `TCP_NODELAY` + buffered streaming for ~22 FPS mirroring.

## [2.1.0] - 2026-12-16
### Added
- **Android Screen Mirroring & Remote Touch Control**: Live `MediaProjection` casting over TCP port `48724` into the Mac `Phone Screen` tab with click, swipe, and `Back / Home / Recents` navigation via `AccessibilityService`.
### Fixed
- **Mac-to-Phone Calling**: Switched outbound calls to `TelecomManager.placeCall()` for reliable background call initiation on Android 10+.
- **Call Audio Bridge**: Added explicit `AVCaptureDevice.requestAccess(for: .audio)` on Mac and connection retry loop on port `48722`.
- **Tab Auto-Reset**: Persisted `DashboardUIState` as `@StateObject` in `PhoneLinkMacApp`.

## [2.0.0] - 2026-12-16
### Added
- **Liquid Glass macOS UI**: Translucent `.ultraThinMaterial` cards, ambient gradient backdrop, and **Privacy Lock** mode.
- **Dialer, Contacts, Photos, File Transfer, Clipboard, Find My Phone & Media Remote**: Full continuity suite over local TCP ports `48721–48723`.
- **Enhanced App Icon**: Studio-grade glassmorphic squircle icon for macOS (`.icns`) and Android (`mipmap-*`).

## [1.1.0] - 2026-12-16
### Added
- Two-pane SMS Inbox sync (`Telephony.Sms`), Answer/Decline/End call controls, and live Mac mic/speaker audio bridge (`AVAudioEngine`).

## [1.0.0] - 2026-12-16
### Added
- Initial release with Bonjour discovery (`_phonelink._tcp`), 6-digit PIN pairing, real-time notification mirroring, incoming/missed call alerts, and DMG + APK installers.
