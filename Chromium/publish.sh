#!/usr/bin/env bash
# Licensed under GPL-3.0. See LICENSE.
# Packs the built Vega Chromium.app and writes the signed chromium.json Vega's first-use download and updates read.
#   Chromium/publish.sh OLDEST_VEGA_BUILD             the zip and chromium.json in build/chromium-out, nothing published
#   Chromium/publish.sh OLDEST_VEGA_BUILD --publish   also the GitHub release and the manifest on gh-pages
# Before: raise CFBundleVersion in Chromium/Info.plist.in and run Chromium/build.sh. For a trial, BASE_URL is where the zip is.
set -euo pipefail
VEGA="${1:?usage: Chromium/publish.sh OLDEST_VEGA_BUILD [--publish]}"
cd "$(dirname "$0")/.."
REPO="ClarifyingChaos/vega-browser"
APP="build/chromium/Release/Vega Chromium.app"; OUT="build/chromium-out"
codesign --verify --deep --strict "$APP"
[[ "$(codesign -dv "$APP" 2>&1)" =~ TeamIdentifier=[A-Z0-9]{10} ]] || { echo "not signed with a certificate: Vega would refuse it"; exit 1; }
BUILD=$(plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist")
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
TAG="chromium-$VERSION-$BUILD"; ZIP="$OUT/Vega-Chromium-$VERSION-$BUILD.zip"
SIGN="$(find build ~/Developer/Vega/build -path '*sparkle/Sparkle/bin/sign_update' 2>/dev/null | head -1)"
rm -rf "$OUT"; mkdir -p "$OUT"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
BASE="${BASE_URL:-https://github.com/$REPO/releases/download/$TAG}"
printf '{"build":%s,"version":"%s","url":"%s","size":%s,"sha256":"%s","vega":%s}' "$BUILD" "$VERSION" "$BASE/$(basename "$ZIP")" \
  "$(stat -f %z "$ZIP")" "$(shasum -a 256 "$ZIP" | cut -d' ' -f1)" "$VEGA" > "$OUT/manifest.json"
printf '{"manifest":"%s","signature":"%s"}\n' "$(base64 -i "$OUT/manifest.json")" "$("$SIGN" -p "$OUT/manifest.json")" > "$OUT/chromium.json"
cat "$OUT/manifest.json"; echo
[[ "${2:-}" == "--publish" ]] || { echo "nothing published"; exit 0; }
[[ -z "${BASE_URL:-}" ]] || { echo "BASE_URL is for trials"; exit 1; }
gh release create "$TAG" "$ZIP" --repo "$REPO" --latest=false --title "Chromium $VERSION for Vega" --notes "Vega downloads this by itself when you choose Chromium. Nothing to install by hand."
git clone -q --depth 1 --branch gh-pages "$(git remote get-url origin)" "$OUT/gh-pages"
cp "$OUT/chromium.json" "$OUT/gh-pages/"
git -C "$OUT/gh-pages" add chromium.json && git -C "$OUT/gh-pages" commit -qm "Chromium $VERSION ($BUILD)" && git -C "$OUT/gh-pages" push -q origin gh-pages
