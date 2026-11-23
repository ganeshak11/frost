#!/usr/bin/env bash
# build.sh [--install] [App ...] : the Fossify apps in Frost, built from source.
#
# Fossify (github.com/FossifyOrg, GPL-3.0) is the open-source "Simple" app suite:
# gallery, calendar, clock, contacts, phone, messages, files, notes, music...
# They all take their look from one shared library, org.fossify:commons, so:
#   1. for each commons release the apps pin, clone it, run frost_commons.py
#      (Frost colours, Material You off, Rufscript, rounder dialogs) and publish
#      it to ~/.m2 as <version>-frost;
#   2. clone each app at its latest release, point it at <version>-frost, build
#      the "foss" flavour and sign it with the Frost key (../sign.sh makes it);
#   3. --install puts them on the phone over adb (first time only: a copy from
#      F-Droid/Play has another signature and is replaced, losing its settings).
# With app names (e.g. "Gallery Notes") only those are built.
# The same script runs on GitHub Actions (.github/workflows/fossify.yml), all apps in
# parallel; there the APKs come out as a downloadable artifact.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
APPS_ALL=(Calculator Calendar Camera Clock Contacts Documents File-Manager Gallery Keyboard
          Launcher Messages Music-Player Notes Paint Phone Voice-Recorder)
INSTALL=0; APPS=()
for a in "$@"; do [ "$a" = --install ] && INSTALL=1 || APPS+=("$a"); done
[ ${#APPS[@]} -gt 0 ] || APPS=("${APPS_ALL[@]}")

KEYDIR="$HOME/.local/share/glass-theme/android"
WORK="$KEYDIR/src/fossify"
OUT="$KEYDIR/fossify"
SDK="${ANDROID_HOME:-$HOME/Android/Sdk}"
mkdir -p "$WORK" "$OUT"
LOG="$OUT/build.log"; : > "$LOG"

# Fonts (installed by system-install.sh), the Frost key, a JDK 17+ with javac
RUF=${RUFSCRIPT:-$(fc-match -f '%{file}' Rufscript 2>/dev/null | grep -i rufscript || true)}
[ -n "$RUF" ] || { echo "Rufscript not installed (run system-install.sh)"; exit 1; }
[ -f "$KEYDIR/frost-test.jks" ] || { echo "No Frost key yet: run ../sign.sh once"; exit 1; }
if [ -z "${JAVA_HOME:-}" ] || [ ! -x "$JAVA_HOME/bin/javac" ]; then
  for j in /usr/lib/jvm/java-21-openjdk-amd64 /usr/lib/jvm/java-17-openjdk-amd64; do
    [ -x "$j/bin/javac" ] && { JAVA_HOME=$j; break; }; done
fi
export JAVA_HOME ANDROID_HOME=$SDK
export SIGNING_KEY_ALIAS=frost SIGNING_STORE_FILE="$KEYDIR/frost-test.jks"
SIGNING_STORE_PASSWORD=$(cat "$KEYDIR/frost-test.pass"); SIGNING_KEY_PASSWORD=$SIGNING_STORE_PASSWORD
export SIGNING_STORE_PASSWORD SIGNING_KEY_PASSWORD
# The laptop has ~5 GB RAM: one gradle at a time, small heaps, no daemon left behind.
# CI (fossify.yml, 16 GB runners) raises these with FROST_GRADLE_HEAP / FROST_GRADLE_WORKERS.
GRADLE=(./gradlew --no-daemon -q "-Dorg.gradle.jvmargs=-Xmx${FROST_GRADLE_HEAP:-2g} -XX:MaxMetaspaceSize=768m"
        -Dkotlin.daemon.jvm.options=-Xmx1g -Porg.gradle.parallel=false -Porg.gradle.workers.max=${FROST_GRADLE_WORKERS:-2})

latest_tag() { git ls-remote --tags --refs "https://github.com/FossifyOrg/$1.git" | awk -F/ '{print $3}' | sort -V | tail -1; }
fresh_clone() { rm -rf "$WORK/$1"; git clone -q --depth 1 --branch "$2" "https://github.com/FossifyOrg/$1.git" "$WORK/$1"; }

build_commons() {   # $1 = commons version
  local v=$1 dir="$WORK/commons-$1" m2="$HOME/.m2/repository/org/fossify/commons/$1-frost"
  local stamp; stamp=$(cat "$HERE/frost_commons.py" "$HERE/FrostGlass.kt" "$RUF" | sha1sum | cut -c1-12)
  # rebuilt whenever the Frost patch (or the font) changes
  [ "$(cat "$m2/.frost-stamp" 2>/dev/null)" = "$stamp" ] && return 0
  echo "commons $v → $v-frost"
  rm -rf "$dir"; git clone -q --depth 1 --branch "$v" https://github.com/FossifyOrg/commons.git "$dir"
  python3 "$HERE/frost_commons.py" "$dir" | tee -a "$LOG"
  mkdir -p "$dir/commons/src/main/res/font"; cp "$RUF" "$dir/commons/src/main/res/font/rufscript.ttf"
  echo "sdk.dir=$SDK" > "$dir/local.properties"
  (cd "$dir" && "${GRADLE[@]}" :commons:publishToMavenLocal -PVERSION="$v-frost") >>"$LOG" 2>&1 || return 1
  echo "$stamp" > "$m2/.frost-stamp"
}

install_app() {    # $1 = app: install over adb; replaces a copy signed by someone else
  local apk="$OUT/$1-frost.apk" pkg
  pkg=$("$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)/aapt2" dump packagename "$apk")
  if ! adb install -r "$apk" >/dev/null 2>&1; then
    adb uninstall "$pkg" >/dev/null 2>&1   # another signature (F-Droid/Play copy)
    adb install "$apk" >/dev/null || { echo "   install failed: $1"; return 1; }
  fi
  echo "   installed $1 ($pkg)"
}

OK=(); FAILED=()
for app in "${APPS[@]}"; do
  tag=$(latest_tag "$app"); [ -n "$tag" ] || { FAILED+=("$app(no tag)"); continue; }
  echo "== $app $tag"
  fresh_clone "$app" "$tag" || { FAILED+=("$app(clone)"); continue; }
  cd "$WORK/$app"
  cv=$(grep -E '^commons *=' gradle/libs.versions.toml | cut -d'"' -f2)
  if ! build_commons "$cv"; then FAILED+=("$app(commons $cv)"); cd "$WORK"; continue; fi
  sed -i -E "s/^commons *= *\"[^\"]+\"/commons = \"$cv-frost\"/" gradle/libs.versions.toml
  sed -i -E 's/^VERSION_NAME=(.*)$/VERSION_NAME=\1-frost/' gradle.properties
  # Home-screen name "frost-<Name>" in every language, so these never get mixed
  # up with the phone's own Gallery/Clock/... while both are installed.
  name=$(grep -h 'name="app_launcher_name"' app/src/main/res/values/*.xml | head -1 | sed -E 's/.*>([^<]*)<.*/\1/')
  grep -rl 'name="app_launcher_name"' app/src/main/res/values*/ | xargs sed -i -E \
    "s|(<string name=\"app_launcher_name\"[^>]*>)[^<]*(</string>)|\1frost-$name\2|"
  grep -q 'mavenLocal()' settings.gradle.kts || sed -i 's/mavenCentral()/mavenCentral()\n        mavenLocal()/' settings.gradle.kts
  echo "sdk.dir=$SDK" > local.properties
  echo "-- $app" >>"$LOG"
  if "${GRADLE[@]}" assembleFossRelease >>"$LOG" 2>&1; then
    apk=$(ls app/build/outputs/apk/foss/release/*.apk | head -1)
    cp "$apk" "$OUT/$app-frost.apk"; OK+=("$app"); echo "   built $OUT/$app-frost.apk"
    [ $INSTALL = 1 ] && install_app "$app"
  else
    FAILED+=("$app"); echo "   FAILED (see $LOG)"
  fi
  cd "$WORK"
done

echo; echo "built: ${OK[*]:-none}"; [ ${#FAILED[@]} -eq 0 ] || echo "failed: ${FAILED[*]}"
[ ${#FAILED[@]} -eq 0 ]
