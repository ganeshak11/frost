#!/usr/bin/env bash
# build.sh [--install] : Material Files in the Frost look, built from source.
#
# Material Files (github.com/zhanghai/MaterialFiles, GPL-3.0) is open source and
# themed with ordinary Android resources, so no APK patching: clone the tagged
# release, apply frost.patch, build the F-Droid (free) variant, sign it with the
# Frost key. What the patch does, matching Frost Mobile (FrostTheme.kt):
#   - adds "frost" to the app's theme colours (#F21D43), via the app's own
#     generator utils/generate-custom-themes.sh; obsidian #0B0B0E surfaces;
#   - the wallpaper shows behind a dimmed window, with the toolbar in a glass pill
#     and the file list on one glass panel (radius 18, hairline white border);
#   - Rufscript for all text, JetBrains Mono for sizes and dates (the fonts are
#     copied in from the system, see below);
#   - every file icon in Frost red on a glass tile; selected rows a rounded red
#     wash; the drawer, menus and selection bar on Frost sheets; a square-ish red FAB;
#   - defaults on a fresh install: dark mode on, black night mode on, Frost colour;
#   - versionName 1.7.5-frost.
#
# Normally built on GitHub Actions (.github/workflows/materialfiles.yml); the APK
# comes out as a downloadable artifact. Run locally only if needed.
#
# --install also puts it on the phone over adb. The first time, the F-Droid copy
# has to be uninstalled (different signature), which resets the app's settings
# and bookmarks; your files are untouched. Later builds install as updates.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
TAG=${MATERIALFILES_TAG:-v1.7.5}
WORK="$HOME/.local/share/glass-theme/android/src"
SRC="$WORK/MaterialFiles"
KEYDIR="$HOME/.local/share/glass-theme/android"
OUT="$KEYDIR/me.zhanghai.android.files"
SDK="${ANDROID_HOME:-$HOME/Android/Sdk}"
mkdir -p "$WORK" "$OUT"

# Fresh checkout of the tag every time, so the patch always applies to clean source.
rm -rf "$SRC"
git clone -q --depth 1 --branch "$TAG" https://github.com/zhanghai/MaterialFiles.git "$SRC"
cd "$SRC"
git apply "$HERE/frost.patch"

# Frost's fonts (installed by system-install.sh), bundled as app resources.
font() { fc-match -f '%{file}' "$1" 2>/dev/null | grep -i "$2" || true; }
RUF=$(font Rufscript rufscript); MONO=$(font 'JetBrains Mono:style=Regular' jetbrains)
[ -n "$RUF" ] && [ -n "$MONO" ] || { echo "Rufscript / JetBrains Mono not installed (run system-install.sh)"; exit 1; }
mkdir -p app/src/main/res/font
cp "$RUF" app/src/main/res/font/rufscript.ttf
cp "$MONO" app/src/main/res/font/jetbrains_mono.ttf

# The F-Droid build: drop the non-free parts (Firebase Crashlytics) the same way
# F-Droid does, by deleting the marked blocks and the nonfree sources.
grep -rl '#ifdef NONFREE' app | while read -r f; do
  sed -i '/\/\/#ifdef NONFREE/,/\/\/#endif/d' "$f"
done
rm -rf app/src/main/java/me/zhanghai/android/files/nonfree app/google-services.json

# Use the newest NDK already installed instead of downloading the pinned one.
NDK=$(ls "$SDK/ndk" 2>/dev/null | sort -V | tail -1)
[ -n "$NDK" ] || { echo "No NDK in $SDK/ndk (install one with sdkmanager)"; exit 1; }
sed -i -E "s/ndkVersion '[^']+'/ndkVersion '$NDK'/" app/build.gradle
echo "sdk.dir=$SDK" > local.properties

# Signed with the Frost key (made by ../sign.sh on first use).
[ -f "$KEYDIR/frost-test.jks" ] || { echo "No Frost key yet: run ../sign.sh once"; exit 1; }
export STORE_FILE="$KEYDIR/frost-test.jks" KEY_ALIAS=frost
STORE_PASSWORD=$(cat "$KEYDIR/frost-test.pass"); KEY_PASSWORD=$STORE_PASSWORD
export STORE_PASSWORD KEY_PASSWORD

# Gradle needs a full JDK (17+) with javac; some distro "openjdk" packages are runtime only.
if [ -z "${JAVA_HOME:-}" ] || [ ! -x "$JAVA_HOME/bin/javac" ]; then
  JAVA_HOME=$(ls -d /usr/lib/jvm/*/ 2>/dev/null | sort -rV | while read -r j; do
    [ -x "$j/bin/javac" ] && { echo "${j%/}"; break; }; done)
  [ -n "$JAVA_HOME" ] || { echo "No JDK with javac in /usr/lib/jvm (install openjdk-17-jdk)"; exit 1; }
fi
export JAVA_HOME
./gradlew -q --no-daemon assembleRelease
cp app/build/outputs/apk/release/app-release.apk "$OUT/materialfiles-frost.apk"
echo "built: $OUT/materialfiles-frost.apk"

if [ "${1:-}" = --install ]; then
  if ! adb install -r "$OUT/materialfiles-frost.apk"; then
    echo "Signature differs from the installed copy (F-Droid). Replacing it: this resets"
    echo "Material Files' settings and bookmarks, not your files."
    adb uninstall me.zhanghai.android.files
    adb install "$OUT/materialfiles-frost.apk"
  fi
fi
