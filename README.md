# Daisy Notes

Write notes and discover related articles and photos.

**[daisynotes.app](https://daisynotes.app)** · [Download for macOS](https://github.com/appsicle/daisynotes/releases/latest/download/DaisyNotes.dmg)

Daisy Notes is a native macOS writing app, written in [Blood](https://blood-lang.org).

- **Local-first**: every word in one SQLite file on disk, saved on every pause.
- **Native**: no web view. Core Text shaping, Metal rendering.

Needs an Apple silicon Mac on macOS 15 or later.

## Discoveries

Discoveries runs automatically while the sidebar is open. After a pause Daisy looks back up to eight nonempty lines (2 KB) from the cursor, or uses the selected text alone. Apple’s on-device language model generates a short search on supported Macs with Apple Intelligence enabled. Other Macs use local language tagging to extract a few subject words. Only the resulting query goes to Exa. The local filter can miss sensitive text. Close the sidebar before writing anything private. The app fetches preview images and sometimes page metadata from HTTPS source sites. Pinned links and excerpts stay in the local database.

Search uses Exa’s rate-limited hosted MCP server by default. If a local Exa key is already in macOS Keychain, the app uses direct search billed to that account.

## Develop

Build with Xcode 26 or newer for the Foundation Models SDK. The app still targets macOS 15.

```sh
scripts/build.sh             # dist/daisynotes
scripts/package.sh --local   # dist/DaisyNotes.app, ad-hoc signed
cd blood && blood test       # the whole suite; add --release --seeds 0:4000 -k random for a long sweep
```

Try the app on throwaway notes with `DAISYNOTES_DATA_DIR=/tmp/daisy dist/DaisyNotes.app/Contents/MacOS/DaisyNotes`.
To run it offscreen and take screenshots, set `DAISYNOTES_SCRIPT` (see `blood/src/dev.blood`).

## Ship

```sh
scripts/package.sh   # release build → dist/DaisyNotes.app + DaisyNotes.dmg + DaisyNotes.zip
scripts/release.sh   # the above, then tag the version and publish the GitHub release
```

`package.sh` assembles the bundle (Info.plist + icns from `scripts/make-icon.swift`).
When a Developer ID certificate and a notary keychain profile are present, it
signs with the Developer ID and **notarizes + staples both the app and the DMG**;
otherwise it ad-hoc signs (fine for local runs).

**Stable releases are cut locally**, not in CI — the certificate and notary
credentials live in the local keychain. `scripts/release.sh` builds, notarizes,
tags `v$VERSION`, and publishes the release whose `DaisyNotes.dmg` the landing
page serves. CI only publishes ad-hoc pre-releases for testing. See
[RELEASE.md](RELEASE.md) for the full runbook and one-time setup.

## Layout

| in `blood/src` | owns |
|---|---|
| `core` | the document: text, styles, blocks, undo, the file format, Markdown |
| `page` | the editor: line breaking, carets, clicks, what each key does |
| `store` | SQLite |
| `app` | the window's state and how it's drawn |
| `native` | the C and Objective-C that talks to macOS, SQLite and Exa |
| `main.blood`, `dev.blood` | the event loop, menus, and the offscreen test driver |

`PLAN.md` is the original product plan. Its engineering sections describe the Rust version, up to 0.1.10.

`marketing/` is the landing page — a Vite static site deployed to Cloudflare
Pages at [daisynotes.app](https://daisynotes.app) (see `.github/workflows/marketing.yml`).
