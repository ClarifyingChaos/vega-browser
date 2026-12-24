#!/usr/bin/env bash
# Licensed under GPL-3.0. See LICENSE.
#
# An isolated copy of a Debug build for testing, beside the real Vega: its own bundle id, data and Keychain items.
#
#   scripts/test-copy.sh start [path/to/Vega.app]   copy, sign, launch as "Vega Test"
#   scripts/test-copy.sh stop                        quit it and delete everything it wrote
#   scripts/test-copy.sh signed-in start|stop|forget the same beside it, for sites that need a sign-in: stop keeps its
#                                                    data and sign-ins for the next build, forget deletes them
set -euo pipefail
ID="com.vega.uitest"
COPY="vega-test-copy"
TEST_HELPER="build/chromium/Test/Vega Chromium.app"
CHROMIUM_KEY="Vega Chromium Testing"  # The real helper's is "Vega Chromium Storage"; same length, see Chromium/sign.sh.
KEEP=""
if [[ "${1:-}" == signed-in ]]; then
  # Not under "$ID": stop deletes everything whose name starts with that.
  ID="com.vega.signedin"; COPY="vega-signedin-copy"; TEST_HELPER="build/chromium/SignedIn/Vega Chromium.app"
  CHROMIUM_KEY="Vega Chromium SignIns"; KEEP=1
  shift
fi
PREFIX="$ID.kc"
DIR="$(cd "${TMPDIR:-/tmp}" && pwd -P)/$COPY"
MATCH="$COPY/Vega Test.app/Contents/MacOS/"
cd "$(dirname "$0")/.."

case "${1:-}" in
start)
  SRC="${2:-build/Build/Products/Debug/Vega.app}"
  [[ -d "$SRC" ]] || { echo "no build at $SRC"; exit 1; }
  pgrep -f "$MATCH" >/dev/null && { echo "a test copy is already running; run stop first"; exit 1; }
  rm -rf "$DIR" && mkdir -p "$DIR"
  cp -R "$SRC" "$DIR/Vega Test.app"
  PLIST="$DIR/Vega Test.app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" -c "Set :CFBundleName Vega Test" "$PLIST"
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Vega Test" "$PLIST" 2>/dev/null || true
  # A real certificate when there is one: an ad hoc build is a new app to the Keychain, which then asks for each password.
  IDENTITY=$(security find-identity -v -p codesigning | grep -m1 "Apple Development" | grep -oE '"[^"]+"' | tr -d '"' || true)
  codesign --force --deep --sign "${IDENTITY:--}" --entitlements Nook/Nook-CI.entitlements "$DIR/Vega Test.app" 2>/dev/null
  defaults write "$ID" fork.keychain.testPrefix -string "$PREFIX"
  # A built Chromium helper: the copy gets its own, with its own Keychain item for Chromium's cookie key.
  # Beside the build, not in the temporary folder: Chromium launched from there fails its sandbox setup and quits.
  if [[ -d "build/chromium/Release/Vega Chromium.app" ]]; then
    rm -rf "$TEST_HELPER" && mkdir -p "$(dirname "$TEST_HELPER")"
    cp -R "build/chromium/Release/Vega Chromium.app" "$TEST_HELPER"
    Chromium/sign.sh "$TEST_HELPER" "$CHROMIUM_KEY" 2>/dev/null
    defaults write "$ID" fork.chromium.helper -string "$(pwd)/$TEST_HELPER"
  fi
  defaults write "$ID" settings.didFinishOnboarding -bool true
  defaults write "$ID" fork.tour.seen -bool true
  defaults write "$ID" skipLegacyMigration -bool true
  # Fail closed: never launch unless the copy is set to its own Keychain items (the app also isolates itself).
  [[ "$(defaults read "$ID" fork.keychain.testPrefix 2>/dev/null)" == "$PREFIX" ]] || { echo "test prefix not set; not launching"; exit 1; }
  open -n "$DIR/Vega Test.app"
  echo "started: $DIR/Vega Test.app ($ID, Keychain prefix $PREFIX)"
  ;;
stop|forget)
  pkill -f "$MATCH" 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "$MATCH" >/dev/null || break; sleep 0.5; done
  pgrep -f "$MATCH" >/dev/null && { echo "the test copy did not quit"; exit 1; }
  # Its Chromium helper quits when the copy does, then stops writing to the copy's data.
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "data-root=.*/$ID/Chromium" >/dev/null || break; sleep 0.5; done
  if [[ -n "$KEEP" && "$1" == stop ]]; then echo "stopped, sign-ins kept: $ID"; exit 0; fi
  defaults delete "$ID" 2>/dev/null || true
  rm -rf "$DIR" "$(dirname "$TEST_HELPER")" ~/Library/Preferences/"$ID".plist
  for d in "Application Support" Caches WebKit HTTPStorages "Saved Application State"; do rm -rf ~/Library/"$d"/"$ID"*; done
  # The copy's own Keychain items, and nothing else: services (sign-ins, keys) and security domains (saved logins)
  # that start with its prefix.
  security dump-keychain 2>/dev/null | sed -n 's/.*"svce"<blob>="\('"$PREFIX"'[^"]*\)".*/\1/p' | sort -u | while read -r svc; do
    while security delete-generic-password -s "$svc" >/dev/null 2>&1; do :; done
  done
  security dump-keychain 2>/dev/null | sed -n 's/.*"sdmn"<blob>="\('"$PREFIX"'[^"]*\)".*/\1/p' | sort -u | while read -r dom; do
    while security delete-internet-password -d "$dom" >/dev/null 2>&1; do :; done
  done
  # Its Chromium helper's cookie key.
  while security delete-generic-password -s "$CHROMIUM_KEY" >/dev/null 2>&1; do :; done
  # WebKit's own key for the copy's site data.
  security delete-generic-password -a "com.apple.WebKit.WebCrypto.master+$ID" >/dev/null 2>&1 || true
  echo "stopped and cleaned: $ID"
  ;;
*) echo "usage: scripts/test-copy.sh [signed-in] start [app] | stop | forget"; exit 1 ;;
esac
