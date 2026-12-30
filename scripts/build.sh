#!/bin/bash
# Build the app's binary to dist/daisynotes.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
command -v blood >/dev/null || { echo "Install Blood first: https://blood-lang.org" >&2; exit 1; }
export BLOOD_TOOLCHAIN=0.0.26
blood toolchain list | grep -q "$BLOOD_TOOLCHAIN" || blood toolchain install "$BLOOD_TOOLCHAIN"
mkdir -p dist
swiftc -O -parse-as-library -emit-library -target arm64-apple-macosx15.0 \
  -Xlinker -install_name -Xlinker @rpath/Discovery.dylib \
  blood/src/native/Discovery.swift -o dist/Discovery.dylib
cd blood
blood build daisynotes.main -o ../dist/daisynotes
