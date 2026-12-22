#!/usr/bin/env python3
# Licensed under GPL-3.0. See LICENSE.
"""Fails when the CEF project has a newer stable build than the one in Vega Chromium: a newer one carries security fixes.

  scripts/check-chromium-update.py [OURS]   OURS defaults to the newest helper published for Vega
"""
import base64, json, sys, urllib.request

HELPER = "https://clarifyingchaos.github.io/vega-browser/chromium.json"
INDEX = "https://cef-builds.spotifycdn.com/index.json"


def fetch(url):
    try:
        with urllib.request.urlopen(url, timeout=60) as answer:
            return json.load(answer)
    except OSError as error:  # Offline is a failure too: nothing was checked.
        sys.exit(f"could not read {url}: {error}")


def number(version):
    return tuple(int(part) for part in version.split("."))


def newest(index):
    """The newest stable (Chromium version, CEF version) for this Mac's processor."""
    return max(((b["chromium_version"], b["cef_version"]) for b in index["macosarm64"]["versions"] if b["channel"] == "stable"),
               key=lambda pair: number(pair[0]))


if __name__ == "__main__":
    ours = sys.argv[1] if len(sys.argv) > 1 else json.loads(base64.b64decode(fetch(HELPER)["manifest"]))["version"]
    chromium, cef = newest(fetch(INDEX))
    if number(chromium) > number(ours):
        sys.exit(f"Chromium {chromium} is out (CEF {cef}), Vega's is {ours}: build and publish it first (Chromium/build.sh, Chromium/publish.sh)")
    print(f"Chromium {ours} is the newest stable")
