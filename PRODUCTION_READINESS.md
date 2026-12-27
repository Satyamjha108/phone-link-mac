# Production Readiness Checklist

Status for **Phone Link for Mac** (`phone-link-mac`: macOS SwiftUI + Android Kotlin + Windows + GitHub Pages docs):

- **FAST**
  - Local LAN direct TCP streaming (ports `48721-48724`) with zero cloud relay hop.
  - Static project site served via GitHub Pages CDN.
- **SECURE**
  - Detailed `SECURITY.md` with transparent transport model, permission justification table, and threat model.
  - 6-digit pairing PIN + trusted UUID session token + `PeerGuard` IP gating on secondary sockets.
  - Reproducible GitHub Actions builds with `SHA256SUMS.txt`.
  - Added `docs/privacy.html` and `docs/terms.html`.
  - **Planned hardening:** TLS 1.3 / AES-256-GCM framing across all four TCP ports + cryptographic token binding on secondary ports.
- **RELIABLE**
  - Automated CI/release/Windows build workflows (`ci.yml`, `release.yml`, `build-windows.yml`).
  - Versioned releases for safe rollback.
- **PRETTY (Anti-Pattern Audit)**
  - Real macOS/Android screenshots and live demo GIF.
  - Added Privacy Policy and Terms of Service pages.
- **SCALABLE**
  - Peer-to-peer local continuity app; no central backend to scale.

*Not applicable to a local LAN continuity suite:* Redis, DB pagination/read replicas, Argon2id, RBAC, job queues, payment idempotency keys.
