#!/usr/bin/env bash
# apply.sh <package> <map.toml> [--replace]
#   Pull an installed React Native app off the phone (adb), recolour it with the
#   map, re-sign it with the Frost key and install it back.
#
#   The first time an app is Frost-signed its signature changes, so Android will
#   only take it after the original is uninstalled, which wipes the app's data.
#   That needs --replace. After that, re-applying installs as an update.
#
#   Originals and builds are kept in ~/.local/share/glass-theme/android/<package>/,
#   so `adb install` of the -orig.apk there (after an uninstall) goes back.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
PKG=${1:?package}; MAP=${2:?map.toml}; REPLACE=${3:-}
OUT="$HOME/.local/share/glass-theme/android/$PKG"
mkdir -p "$OUT"

paths=$(adb shell pm path "$PKG" | tr -d '\r' | cut -d: -f2)
[ -n "$paths" ] || { echo "$PKG is not installed"; exit 1; }
[ "$(wc -l <<<"$paths")" -eq 1 ] || { echo "$PKG is a split APK; only single APKs are supported"; exit 1; }

# Keep the very first pull: later pulls would be the Frost build itself.
[ -f "$OUT/$PKG-orig.apk" ] || adb pull "$paths" "$OUT/$PKG-orig.apk"
python3 -I "$HERE/frostapk.py" patch "$OUT/$PKG-orig.apk" "$MAP" "$OUT/$PKG-unsigned.apk"
"$HERE/sign.sh" "$OUT/$PKG-unsigned.apk" "$OUT/$PKG-frost.apk"
rm -f "$OUT/$PKG-unsigned.apk"

if ! adb install -r "$OUT/$PKG-frost.apk"; then
  if [ "$REPLACE" = --replace ]; then
    adb uninstall "$PKG" && adb install "$OUT/$PKG-frost.apk"
  else
    echo "Signature differs from the installed app. Re-run with --replace to uninstall it"
    echo "first (this wipes the app's data)."
    exit 1
  fi
fi
echo "Frost applied to $PKG"
