# AGENTS.md — Phone Link for Mac

Workspace rules and verified build commands for `Satyamjha108/phone-link-mac`.

## Core Identifiers & Wire Protocol
- **Bundle / Application ID**: `com.phonelink.mac` (macOS & Android)
- **Current release version**: `v1.0.0` (keep `README.md`, `SECURITY.md`, `CHANGELOG.md`, `docs/index.html`, `scripts/build_dmg.sh`, and `android-app/app/build.gradle.kts` in sync)
- **TCP wire ports (do not break framing)**:
  - `48721` — Control, pairing (6-digit PIN + UUID `session_token`), notifications, SMS, contacts, clipboard, touch/nav gestures (newline-delimited JSON)
  - `48722` — Two-way 16 kHz mono PCM call audio & media audio
  - `48723` — Binary file & photo transfer
  - `48724` — Live JPEG screen mirroring stream
- **Bonjour service**: `_phonelink._tcp`
- **Protocol spec**: `docs/PROTOCOL.md`

## Build & Verification Commands

### macOS App (`macos-app/`)
```bash
# Build (debug)
swift build --package-path macos-app

# Run unit tests
swift test --package-path macos-app

# Build release .app + .dmg (non-interactive)
bash scripts/build_dmg.sh
# Output: dist/PhoneLinkMac.app, dist/PhoneLinkMac.dmg
```

### Android App (`android-app/`)
No Gradle wrapper (`gradlew`) is committed; use system Gradle (`8.7`) with **JDK 17** and **Android SDK 34**.
```bash
cd android-app
gradle assembleDebug --no-daemon
gradle lintDebug --no-daemon
```
CI release signing reads secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) and falls back to `assembleDebug` when unset.

### Windows Beta (`windows-app/`)
```bash
cargo test --manifest-path windows-app/Cargo.toml
```

### Local Simulator (no Android phone required)
```bash
python3 scripts/mock_phone.py --pin <6-DIGIT-PIN>
```

## Repo Conventions & Safety
- Do not modify SwiftUI/Kotlin package structures, `com.phonelink.mac` bundle/app IDs, or TCP `48721–48724` framing without an explicit protocol migration.
- Never hardcode signing keys, keystores, session tokens, or personal credentials.
- Launch/marketing docs live in `docs/` (`docs/LAUNCH_KIT.md`, `docs/PROTOCOL.md`, `docs/index.html`).
- Keep `SECURITY.md` accurate whenever adding permissions or changing transport security.
- Existing `.github/workflows/build-windows.yml` is independent — do not remove it when editing `ci.yml` or `release.yml`.
