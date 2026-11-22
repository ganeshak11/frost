#!/usr/bin/env bash
# sign.sh in.apk out.apk : zipalign + sign with the Frost test key.
# The key lives outside the repo, in ~/.local/share/glass-theme/android/, and is
# made on first run. Keep it: every app you re-sign with it can be updated in
# place later; a new key means uninstalling the app (and its data) again.
set -euo pipefail
BT=$(ls -d ~/Android/Sdk/build-tools/* | sort -V | tail -1)
KEYDIR="$HOME/.local/share/glass-theme/android"
KS="$KEYDIR/frost-test.jks"
PASSF="$KEYDIR/frost-test.pass"
if [ ! -f "$KS" ]; then
  mkdir -p "$KEYDIR"
  ( umask 077
    head -c 24 /dev/urandom | base64 | tr -d '/+=' > "$PASSF"
    keytool -genkeypair -keystore "$KS" -alias frost -keyalg RSA -keysize 2048 -validity 10000 \
      -storepass:file "$PASSF" -keypass:file "$PASSF" -dname "CN=Frost Test" >/dev/null )
fi
"$BT/zipalign" -f -p 4 "$1" "$1.aligned"
# One password file only: apksigner reads --ks-pass and --key-pass as successive
# lines of the same file, so passing it twice fails. The key pass defaults to it.
"$BT/apksigner" sign --ks "$KS" --ks-key-alias frost --ks-pass "file:$PASSF" \
  --out "$2" "$1.aligned" 2> >(grep -v '^WARNING' >&2)
rm -f "$1.aligned" "$2.idsig"
"$BT/apksigner" verify "$2" >/dev/null 2> >(grep -v '^WARNING' >&2) && echo "signed: $2"
