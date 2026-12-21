---
description: Audit and polish a GitHub repository for public release readiness
---

# Repo Polish Workflow (`/repo-polish`)

Use this checklist before public launches or major releases:

1. **Inspect Layout & Permissions**
   - Review directory layout, existing `.github/workflows/`, build scripts, and declared app permissions before editing.
   - Present a short implementation plan Artifact first.

2. **Reproducible CI & Release Workflows (`.github/workflows/`)**
   - Ensure `ci.yml` builds/tests/lints on every push and PR to `main`.
   - Ensure `release.yml` runs on `v*` tags and `workflow_dispatch`, generates `SHA256SUMS.txt`, and publishes release assets via `softprops/action-gh-release@v2`.
   - Never hardcode signing keys, tokens, or personal credentials.

3. **Security & Permissions Audit (`SECURITY.md`)**
   - Document the real transport security model honestly (including encryption gaps if any).
   - Map every sensitive permission to its exact source file.
   - Include local/privacy guarantees, threat model, and vulnerability reporting instructions.

4. **Version Sync, Docs Cleanup & `README.md`**
   - Move launch/marketing notes into `docs/`.
   - Unify version strings across `README.md`, `SECURITY.md`, `CHANGELOG.md`, build configs, and GitHub Pages.
   - Add SHA-256 verification instructions and a Permissions & Privacy section linking to `SECURITY.md`.

5. **Workspace Rules (`AGENTS.md`)**
   - Keep a concise root `AGENTS.md` with verified build/test commands, ports, identifiers, and conventions.

6. **Verify**
   - Validate YAML syntax of all workflow files.
   - Run local build/lint checks and clearly report any environment-only limitations.
