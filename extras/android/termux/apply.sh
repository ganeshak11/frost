#!/data/data/com.termux/files/usr/bin/bash
# Runs INSIDE Termux. Installs the Frost colours, font and a few settings from
# the folder this script sits in (pushed to /sdcard/Download/frost-termux/ by
# install.sh on the laptop).
#
#   bash /sdcard/Download/frost-termux/apply.sh            # apply
#   bash /sdcard/Download/frost-termux/apply.sh --revert   # put back what was there
#
# The first run saves your own colors.properties, font.ttf and termux.properties
# to ~/.termux/frost-backup/ (never overwritten later), so --revert is exact.
# termux.properties is not replaced: only the keys below are set, the rest
# (your extra-keys row and anything else) is left as it is.
set -euo pipefail
SRC=$(cd "$(dirname "$0")" && pwd)
T="$HOME/.termux"
BK="$T/frost-backup"
mkdir -p "$T"

if [ "${1:-}" = --revert ]; then
  [ -d "$BK" ] || { echo "no backup in $BK, nothing to revert"; exit 1; }
  for f in colors.properties font.ttf termux.properties; do
    if [ -e "$BK/$f" ]; then cp "$BK/$f" "$T/$f"; else rm -f "$T/$f"; fi
  done
  rm -rf "$BK"
  termux-reload-settings
  echo "Frost removed, your previous Termux look is back."
  exit 0
fi

if [ ! -r "$SRC/colors.properties" ]; then
  echo "Can't read $SRC. Run termux-setup-storage, allow it, then run this again."
  exit 1
fi

if [ ! -d "$BK" ]; then
  mkdir -p "$BK"
  for f in colors.properties font.ttf termux.properties; do
    if [ -e "$T/$f" ]; then cp "$T/$f" "$BK/$f"; fi
  done
fi

cp "$SRC/colors.properties" "$T/colors.properties"
if [ -e "$SRC/font.ttf" ]; then cp "$SRC/font.ttf" "$T/font.ttf"; fi

# key = value in termux.properties: replace the line if the key is there
# (commented or not), else add it.
setprop() {
  local key=$1 val=$2 file="$T/termux.properties"
  touch "$file"
  if grep -qE "^[#[:space:]]*$key[[:space:]]*=" "$file"; then
    sed -i -E "s|^[#[:space:]]*$key[[:space:]]*=.*|$key = $val|" "$file"
  else
    printf '%s = %s\n' "$key" "$val" >> "$file"
  fi
}
setprop use-black-ui true                 # black drawer, menus and dialogs
setprop terminal-cursor-style bar         # thin beam, like kitty
setprop terminal-cursor-blink-rate 600
setprop terminal-margin-horizontal 6      # a little air at the edges

termux-reload-settings
echo "Frost applied. (Undo: bash $SRC/apply.sh --revert)"
