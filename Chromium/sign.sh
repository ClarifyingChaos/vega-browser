#!/usr/bin/env bash
# Licensed under GPL-3.0. See LICENSE.
# Gives Vega Chromium.app its own Keychain item for Chromium's cookie key, then signs it.
#   Chromium/sign.sh "path/to/Vega Chromium.app" ["Vega Chromium Storage"]
# Official CEF names the item "Chromium Safe Storage", shared with every Chromium browser on the Mac; the name is one
# string in the framework, swapped for one of the same length. Signed with the Apple Development certificate (as
# scripts/sign-local.sh), the Keychain's approval lasts across rebuilds; ad hoc without one.
set -euo pipefail
APP="${1:?usage: Chromium/sign.sh APP [KEYCHAIN_NAME]}"
NAME="${2:-Vega Chromium Storage}"
F="$APP/Contents/Frameworks"
python3 -I - "$F/Chromium Embedded Framework.framework/Chromium Embedded Framework" "$NAME" <<'P'
import sys
path, name = sys.argv[1], sys.argv[2].encode()
known = [b"Chromium Safe Storage", b"Vega Chromium Storage", b"Vega Chromium Testing", b"Vega Chromium SignIns"]
if len(name) != 21: sys.exit(f"Keychain name must be 21 characters: {name!r}")
data = open(path, "rb").read()
found = [k for k in known if data.count(k + b"\0") == 1]
if len(found) != 1 or sum(data.count(k) for k in known) != 1: sys.exit("Keychain name not found exactly once in CEF: check this CEF version")
open(path, "wb").write(data.replace(found[0] + b"\0", name + b"\0"))
P
ID=$(security find-identity -v -p codesigning | grep -m1 "Apple Development" | grep -oE '"[^"]+"' | tr -d '"' || true)
SIGN="${ID:--}"
# Hardened runtime, inside out; Chromium's JIT needs its entitlement.
ENT="$(mktemp)"; trap 'rm -f "$ENT"' EXIT
cat > "$ENT" <<'P'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>com.apple.security.cs.allow-jit</key><true/><key>com.apple.security.cs.disable-library-validation</key><true/></dict></plist>
P
for lib in "$F/Chromium Embedded Framework.framework/Libraries/"*.dylib; do codesign -f -s "$SIGN" -o runtime "$lib"; done
codesign -f -s "$SIGN" -o runtime "$F/Chromium Embedded Framework.framework"
for h in "$F/"*.app; do codesign -f -s "$SIGN" -o runtime --entitlements "$ENT" "$h"; done
# Calls: the app and its plain helper, where Chromium's capture runs, as Chrome's app has. Never the pages' own process.
plutil -insert 'com\.apple\.security\.device\.camera' -bool YES "$ENT"; plutil -insert 'com\.apple\.security\.device\.audio-input' -bool YES "$ENT"
codesign -f -s "$SIGN" -o runtime --entitlements "$ENT" "$F/Vega Chromium Helper.app"
codesign -f -s "$SIGN" -o runtime --entitlements "$ENT" "$APP"
codesign --verify --deep --strict "$APP"
