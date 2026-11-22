#!/usr/bin/env bash
# install.sh : build the Frost Termux theme and put it on the phone (adb), in
# /sdcard/Download/frost-termux/. Then, in Termux:
#
#   bash /sdcard/Download/frost-termux/apply.sh
#
# Android won't let adb write into Termux's own folder, so that last step has
# to run inside Termux. Nothing is installed or patched: Termux and its add-ons
# keep their signatures, packages and files.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

python3 -I "$HERE/build.py" >/dev/null
cp "$HERE/../../../build/termux/colors.properties" "$HERE/apply.sh" "$STAGE/"

# The terminal font of the Frost kitty theme, if it's on this laptop.
FONT=$(fc-match -f '%{file}' 'JetBrainsMono Nerd Font Mono:style=Regular' 2>/dev/null || true)
if [[ "$FONT" == *JetBrainsMono*NerdFontMono* ]]; then
  cp "$FONT" "$STAGE/font.ttf"
else
  echo "JetBrainsMono Nerd Font Mono not found here; Termux keeps its font."
fi

adb shell mkdir -p /sdcard/Download/frost-termux
adb push "$STAGE"/. /sdcard/Download/frost-termux/ >/dev/null
echo "On the phone now. In Termux run:"
echo "  bash /sdcard/Download/frost-termux/apply.sh"
