#!/usr/bin/env bash
# Licensed under GPL-3.0. See LICENSE.
# Builds Vega Chromium.app against an official CEF kit (minimal, macOS arm64, checksum checked).
#   Chromium/build.sh /path/to/cef_binary_..._macosarm64_minimal
set -euo pipefail
KIT="${1:?usage: Chromium/build.sh CEF_KIT_DIR}"
cd "$(dirname "$0")"
OUT="$(pwd)/../build/chromium"
APP="$OUT/Release/Vega Chromium.app"
# Fresh each time: copying the framework over an earlier copy leaves self-links that fail the signature check.
# Before configuring, which is when CMake writes the app's Info.plist: without it the helper has no bundle id, and
# Chromium's same-identity check on its own processes crashes it.
rm -rf "$APP"
cmake -S . -B "$OUT" -G Ninja -DCEF_ROOT="$KIT" -DPROJECT_ARCH=arm64 -Dapi_version=15800 -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$OUT"
[[ -f "$APP/Contents/Info.plist" ]] || { echo "no Info.plist in $APP"; exit 1; }
# The licences Chromium, CEF and Yab ask for, with every copy.
mkdir -p "$APP/Contents/Resources/Licenses"
cp NOTICE YAB-LICENSE ../LICENSE "$APP/Contents/Resources/Licenses/"
cp "$KIT/LICENSE.txt" "$APP/Contents/Resources/Licenses/CEF-LICENSE.txt"; cp "$KIT/CREDITS.html" "$APP/Contents/Resources/Licenses/Chromium-CREDITS.html"
./sign.sh "$APP"  # Its own Keychain name, then signed.
echo "$APP"
