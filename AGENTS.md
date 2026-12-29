# AGENTS.md

Guidance for AI coding agents working in this repo (Codex, Claude, and others).
See **CLAUDE.md** for the project overview and dev commands, and **RELEASE.md**
for the full release runbook.

## Releases are LOCAL, not CI

Stable releases (Developer-ID signed + Apple-notarized) are cut on a local Mac
with `scripts/release.sh`. Signing and notarization need the Developer ID
certificate and the `daisynotes-notary` keychain profile (legacy fallback:
`muse-notary`), which exist only in the local login keychain — **never expect
CI to sign or notarize.** CI (`.github/workflows/release.yml`) intentionally
ad-hoc signs and publishes testing **pre-releases** only.

If asked to "release", "notarize", or "ship", do it locally with
`scripts/release.sh`. Do not try to make CI notarize unless explicitly asked to
wire up signing secrets (the steps are in RELEASE.md).

## Everything else

Build, test and naming rules are in **CLAUDE.md**.
