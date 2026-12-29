#!/bin/bash
# Build the app's binary to dist/daisynotes.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
command -v blood >/dev/null || { echo "Install Blood first: https://blood-lang.org" >&2; exit 1; }
export BLOOD_TOOLCHAIN=0.0.26
blood toolchain list | grep -q "$BLOOD_TOOLCHAIN" || blood toolchain install "$BLOOD_TOOLCHAIN"
mkdir -p dist
cd blood
blood build daisynotes.main -o ../dist/daisynotes
