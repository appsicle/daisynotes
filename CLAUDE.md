# Daisy Notes

A native macOS writing app, written in Blood, with an automatic web search sidebar. Notes live in SQLite on disk.

## Build & test

```sh
scripts/build.sh                # dist/daisynotes
cd blood && blood check && blood test
cd blood && blood test --release --seeds 0:4000 -k "random edits"   # after touching core/
```

The compiler is pinned to Blood 0.0.26 (`blood/package.blood`, `scripts/build.sh`). Never point a
test at the real notes: set `DAISYNOTES_DATA_DIR`. Look at UI changes with `DAISYNOTES_SCRIPT`
(`blood/src/dev.blood`), which runs the real app offscreen and saves PNGs.

## Releasing — DO IT LOCALLY

**Stable releases are cut from a local Mac, never from CI.** Code signing
(Developer ID) and Apple notarization require the certificate and the
`daisynotes-notary` keychain profile, which live only in the local login
keychain. To ship a stable release, run `scripts/release.sh` on your machine —
it builds, signs, notarizes + staples (app and DMG), tags, pushes, and publishes
the GitHub release. CI only produces ad-hoc-signed **pre-releases** for testing;
it does not notarize. Full flow and one-time setup: see **RELEASE.md**.

## Conventions

- The accent is the landing-page light blue `#1E90FF`, and Paper (light) is the
  default appearance. Colors live in `blood/src/app/theme.blood`.
- An older app must still open every note: new formatting goes in optional JSON fields
  (`blood/src/core/format.blood`), and the stored bytes for old features never change.
- A note that can't be read opens locked. Never replace it with a blank one.
- Repo: `github.com/appsicle/daisynotes`. The landing download button points at
  `releases/latest/download/DaisyNotes.dmg`, served by the latest *stable*
  (locally-notarized) release — prereleases never take that slot.
