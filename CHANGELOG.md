# Changelog

All notable changes to **Phone Link for Mac** are documented in this file.

## [3.2.0] - 2026-12-17
### Added
- **System-Wide Phone Media Audio -> Mac Speakers / Headphones**: Uses Android 10+ `AudioPlaybackCaptureConfiguration` during screen casting to mute the phone speaker and stream YouTube, Spotify, Reels, and game audio directly to your Mac.
- **Native Headphone Hot-Swap**: `CallAudioBridge` observes `AVAudioEngineConfigurationChange` so plugging in or connecting headphones/AirPods to your Mac automatically switches audio output natively.

## [3.1.0] - 2026-12-17
### Fixed
- **Call Receive Freeze / Crash**: Made `CallAudioBridge` mic-permission & `AVAudioEngine` initialization completely asynchronous and guarded against zero-rate/channel hardware formats so incoming calls never freeze or crash the Mac app.
- **Tab Auto-Reset Eliminated**: Switched `PhoneLinkMacApp` to a single-window `Window` scene and persisted `selectedTab` in `UserDefaults` so background updates never jump back to Notifications.
- **60/120 FPS Smooth UI**: Removed heavy live multi-orb `.blur(radius: 120)` + `.ultraThinMaterial` re-compositing lag; redesigned both macOS and Android apps with a crisp, color-coded dark slate pro palette.

## [3.0.0] - 2026-12-16
### Added
- **Heavy Fluid Liquid Glass UI**: Layered ambient glow orbs, `.ultraThinMaterial` glass surfaces, top Command Bar (OTP Quick-Copy, 25m Focus Timer, Find Phone), and a new **Overview** Hub tab.
- **Auto-OTP Copier**: Automatically extracts 4–8 digit OTP codes from incoming SMS/notifications and copies them to your Mac clipboard (`OtpExtractor.kt`).
- **Study / Focus Sync**: Start a 25m/50m Focus session on Mac to toggle Android Do Not Disturb (`INTERRUPTION_FILTER_PRIORITY`).
- **Battery Charger Alerts**: Mac notifications when your phone reaches 100% (unplug reminder) or drops to <=15%.
- **Wireless Document Scanner / Camera Snap**: Snap a photo/document from your phone camera directly to Mac (`FileProvider` + `TakePicture`).
### Fixed
- **Find My Phone**: Replaced `Ringtone` with `MediaPlayer` (`USAGE_ALARM`) + temporary max `STREAM_ALARM` volume + `Vibrator` waveform + emergency **Stop Ringing** button so it rings loudly even on silent.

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
