#!/bin/bash
# Package Daisy Notes as a shippable macOS app: release build → DaisyNotes.app bundle
# (Info.plist, icns) → ad-hoc codesign → notarization-shaped zip + DMG.
#
# Usage: scripts/package.sh [--skip-build] [--local]
#   --local  an ad-hoc signed app only: no Developer ID, notarization or DMG
# Output: dist/DaisyNotes.app, dist/DaisyNotes.dmg, dist/DaisyNotes.zip

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/^ *version: "\(.*\)"/\1/p' blood/package.blood)
grep -q "VERSION: str = \"$VERSION\"" blood/src/app/state.blood || { echo "VERSION in state.blood isn't $VERSION" >&2; exit 1; }
SKIP=0 LOCAL=0
for a in "$@"; do case "$a" in --skip-build) SKIP=1 ;; --local) LOCAL=1 ;; esac; done
DIST=dist
APP="$DIST/DaisyNotes.app"

if [[ $SKIP == 0 ]]; then
  echo "── building release binary ──"
  scripts/build.sh
fi

echo "── assembling bundle ──"
rm -rf "$APP" "$DIST/DaisyNotes.dmg" "$DIST/DaisyNotes.zip"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp dist/daisynotes "$APP/Contents/MacOS/DaisyNotes"
cp -R blood/assets/fonts "$APP/Contents/Resources/fonts"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>               <string>Daisy Notes</string>
  <key>CFBundleDisplayName</key>        <string>Daisy Notes</string>
  <key>CFBundleIdentifier</key>         <string>com.daisynotes.editor</string>
  <key>CFBundleVersion</key>            <string>${VERSION}</string>
  <key>CFBundleShortVersionString</key> <string>${VERSION}</string>
  <key>CFBundleExecutable</key>         <string>DaisyNotes</string>
  <key>CFBundleIconFile</key>           <string>DaisyNotes</string>
  <key>CFBundlePackageType</key>        <string>APPL</string>
  <key>LSMinimumSystemVersion</key>     <string>15.0</string>
  <key>LSApplicationCategoryType</key>  <string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key>    <true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key> <true/>
  <key>NSHumanReadableCopyright</key>   <string>© 2026 Daisy Notes</string>
  <key>SUFeedURL</key>                  <string>https://github.com/appsicle/daisynotes/releases/download/updates/appcast.xml</string>
  <key>SUPublicEDKey</key>              <string>6d+Ygcn8WvEF8n5+GzaKcQcZELzb+8Nham5lrXFlPN0=</string>
  <key>SUEnableAutomaticChecks</key>    <true/>
  <key>SUAutomaticallyUpdate</key>      <true/>
  <key>SUScheduledCheckInterval</key>   <integer>3600</integer>
</dict>
</plist>
PLIST

# Embed Sparkle.framework (the auto-updater) before signing, so it's sealed
# inside the bundle. The app loads it from Contents/Frameworks.
echo "── embedding Sparkle.framework ──"
mkdir -p "$APP/Contents/Frameworks"
cp dist/Discovery.dylib "$APP/Contents/Frameworks/"
cp -R third_party/Sparkle/Sparkle.framework "$APP/Contents/Frameworks/"

echo "── rendering icon ──"
ICON_TMP=$(mktemp -d)
swift scripts/make-icon.swift "$ICON_TMP"
iconutil -c icns "$ICON_TMP/DaisyNotes.iconset" -o "$APP/Contents/Resources/DaisyNotes.icns"
rm -rf "$ICON_TMP"

# Sign with Developer ID when one is in the keychain (hardened runtime,
# required for notarization); fall back to ad-hoc for local builds.
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
  | grep -m1 -o '"Developer ID Application[^"]*"' | tr -d '"' || true)
[[ $LOCAL == 1 ]] && IDENTITY=""
if [[ -n "$IDENTITY" ]]; then
  # Sign inside-out (Apple requires it for nested code): Sparkle's sandboxed
  # XPC services first, keeping their own entitlements, then the helpers and
  # framework, then the app. All with the hardened runtime so notarization
  # accepts them. (`--deep` is unreliable for Sparkle's nested bundles.)
  SPK="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
  echo "── signing Sparkle ($IDENTITY) ──"
  codesign -f -o runtime --timestamp --preserve-metadata=entitlements -s "$IDENTITY" "$SPK/XPCServices/Downloader.xpc"
  codesign -f -o runtime --timestamp --preserve-metadata=entitlements -s "$IDENTITY" "$SPK/XPCServices/Installer.xpc"
  codesign -f -o runtime --timestamp -s "$IDENTITY" "$SPK/Autoupdate"
  codesign -f -o runtime --timestamp -s "$IDENTITY" "$SPK/Updater.app"
  codesign -f -o runtime --timestamp -s "$IDENTITY" "$APP/Contents/Frameworks/Sparkle.framework"
  codesign -f -o runtime --timestamp -s "$IDENTITY" "$APP/Contents/Frameworks/Discovery.dylib"
  echo "── signing app ($IDENTITY) ──"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
else
  echo "── signing (ad-hoc; no Developer ID in keychain) ──"
  codesign --force --deep --sign - "$APP"
fi
codesign --verify --strict --deep "$APP"
if [[ $LOCAL == 1 ]]; then echo "built $APP"; exit 0; fi

# Notarize + staple when credentials are stored. Prefer the daisynotes-notary
# keychain profile; fall back to the legacy muse-notary profile from before the
# rename (one-time setup:
#   xcrun notarytool store-credentials daisynotes-notary --apple-id … --team-id … --password …)
NOTARY_PROFILE=""
if [[ -n "$IDENTITY" ]]; then
  for _p in daisynotes-notary muse-notary; do
    if xcrun notarytool history --keychain-profile "$_p" >/dev/null 2>&1; then
      NOTARY_PROFILE="$_p"
      break
    fi
  done
fi

if [[ -n "$NOTARY_PROFILE" ]]; then
  echo "── notarizing app ($NOTARY_PROFILE) ──"
  ditto -c -k --keepParent "$APP" "$DIST/DaisyNotes-notarize.zip"
  xcrun notarytool submit "$DIST/DaisyNotes-notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm -f "$DIST/DaisyNotes-notarize.zip"
fi

echo "── archiving ──"
ditto -c -k --keepParent "$APP" "$DIST/DaisyNotes.zip"

# The installer DMG: DaisyNotes.app beside /Applications on the styled paper
# background (glossy blue arrow, "Drag Daisy Notes into Applications"). The app is baked
# in at image-creation time (macOS 26 denies copying bundles onto mounted
# images), then style-dmg.py writes the .DS_Store onto the mounted volume.
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
swift scripts/make-dmg-background.swift "$STAGE/.background.png"

RW=$(mktemp -d)/DaisyNotes-rw.dmg
hdiutil create -volname "Daisy Notes" -srcfolder "$STAGE" -ov -format UDRW -quiet "$RW"
MOUNT=$(hdiutil attach "$RW" -readwrite -noverify -noautoopen | grep -o '/Volumes/.*')

# ds_store + mac_alias live in the dmgbuild pipx venv (pipx install dmgbuild).
STYLER=$(ls "$HOME/.local/pipx/venvs/dmgbuild/bin/python" 2>/dev/null || true)
if [[ -n "$STYLER" ]]; then
  "$STYLER" scripts/style-dmg.py "$MOUNT" || echo "(DMG styling failed; plain layout)"
else
  echo "(pipx install dmgbuild for the styled DMG window; plain layout)"
fi

sync
hdiutil detach "$MOUNT" -quiet
hdiutil convert "$RW" -format UDZO -o "$DIST/DaisyNotes.dmg" -ov -quiet
rm -rf "$STAGE" "$(dirname "$RW")"

# Staple the DMG itself: the app inside is already notarized, but notarizing
# the final image and attaching its own ticket lets the downloaded .dmg clear
# Gatekeeper offline (no round-trip to Apple on first open).
if [[ -n "$NOTARY_PROFILE" ]]; then
  echo "── notarizing dmg ($NOTARY_PROFILE) ──"
  xcrun notarytool submit "$DIST/DaisyNotes.dmg" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DIST/DaisyNotes.dmg"
fi

echo
echo "shipped:"
du -sh "$APP" "$DIST/DaisyNotes.dmg" "$DIST/DaisyNotes.zip"
