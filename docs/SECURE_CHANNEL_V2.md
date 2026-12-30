# Phone Link v2 Encrypted Channel Specification

Zero-dependency **AES-256-GCM + HKDF-SHA256** framed transport prepared for coordinated rollout across macOS, Android, and Windows (`v2.0.0`).

## Implemented Primitives
- **macOS (Swift `CryptoKit`):** `macos-app/Sources/PhoneLinkCore/SecureChannel.swift` + unit tests in `macos-app/Tests/PhoneLinkCoreTests/SecureChannelTests.swift`
- **Android (Kotlin `javax.crypto`):** `android-app/app/src/main/java/com/phonelink/mac/SecureChannelV2.kt`
- **Windows (Rust `aes-gcm` + `hkdf` + `sha2`):** `windows-app/src/secure_channel.rs` (unit tests included under `#[cfg(test)]`).

## Key Derivation (HKDF-SHA256, RFC 5869)
- **Salt:** `"phonelink-v2-salt:<6-digit-pin>"` (UTF-8)
- **Info (per port):**
  - `48721` (control): `"phonelink-v2-control"`
  - `48722` (audio): `"phonelink-v2-audio"`
  - `48723` (files): `"phonelink-v2-files"`
  - `48724` (mirror): `"phonelink-v2-mirror"`
- **Output:** 32-byte (256-bit) AES key

## Frame Layout
```text
[4-byte big-endian body length][12-byte nonce][ciphertext][16-byte GCM tag]
```
- **Nonce:** `[4-byte direction tag][8-byte big-endian strictly increasing counter]`
  - Mac -> Peer: `0x4D414301`
  - Peer -> Mac: `0x50454501`
- Receivers reject duplicate/out-of-order counters (`replayDetected`), mismatched direction tags, and invalid GCM auth tags (`authenticationFailed`).
- Max plaintext payload per frame: **16 MiB**.

## X25519 Handshake Payload (`protocol_version: 2`)
1. Client sends `pair_request` with `protocol_version: 2` and base64-encoded 32-byte `client_pubkey`.
2. Server responds with `pair_ack` containing `protocol_version: 2` and base64-encoded 32-byte `server_pubkey`.
3. Both sides compute `shared_secret = X25519(local_priv, peer_pub)` and derive 4 distinct 256-bit keys using HKDF-SHA256 below.
4. All subsequent frames on TCP `48721-48724` use the framed AES-256-GCM layout.

## Rollout Plan (Zero Wire Breakage)
1. ~~Complete Windows Rust `SecureChannelV2` module matching this spec.~~ (Done)
2. ~~Add X25519 ephemeral key agreement primitives on macOS & Windows.~~ (Done)
3. ~~Add Android X25519 (`java.security.KeyPairGenerator.getInstance("XDH")`, API 33+).~~ (Done in `SecureChannelV2.kt`; add BouncyCastle fallback only if supporting API 26-32 v2 clients.)
4. ~~Flip TCP ports `48721-48724` to `SecureChannel` frames behind `protocol_version: 2` negotiation.~~ (Wired on macOS + Android API 33+; cross-platform HKDF-SHA256 + AES-256-GCM vector verified byte-for-byte between Swift `CryptoKit` and JVM `javax.crypto`. Test on real dual-device hardware before tagging a release.)
5. Move macOS `trustedTokens` to Keychain and Android `session_token` to EncryptedSharedPreferences.
6. Wire Windows client handshake + ship macOS DMG, Android APK, and Windows binary together.
