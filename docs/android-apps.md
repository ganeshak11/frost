# Frost for Android apps, from the APK alone

Can Frost be put on an Android app you only have as an installed APK, with no source? Yes, for
React Native / Expo apps. This page is the full record: what was tried, what broke, how the tool
works, how to use it, and what the signing key is for.

<img src="screenshots/android-passenger.jpg" width="270" alt="MY(suru) BUS Passenger after the Frost patch: obsidian background, surface-grey cards, Frost red tab and Find Routes button">

*MY(suru) BUS Passenger, patched from its APK. Before: navy `#1e1e2f` background, `#2a2a40`
cards, purple `#8a63d2` accent. After: Frost obsidian, surface and red.*

<img src="screenshots/steam-before.jpg" width="270" alt="Steam sign-in screen as shipped: slate background, blue Sign in button"> <img src="screenshots/steam-after.jpg" width="270" alt="Steam sign-in screen after the Frost patch: obsidian background, surface inputs, Frost red Sign in button">

*Steam from the Play Store, before and after (section 10). The Sign in button is dim in both
because it's disabled until something is typed.*

## Contents

1. [The idea and why React Native](#1-the-idea-and-why-react-native)
2. [What was done, step by step](#2-what-was-done-step-by-step)
3. [Problems hit and how each was solved](#3-problems-hit-and-how-each-was-solved)
4. [The files](#4-the-files)
5. [Using it](#5-using-it)
6. [Writing a colour map](#6-writing-a-colour-map)
7. [The signing key](#7-the-signing-key)
8. [Limits](#8-limits)
9. [Going back](#9-going-back)
10. [Round two: Steam, and the shared-bytes problem](#10-round-two-steam-and-the-shared-bytes-problem)
11. [Which installed apps are worth trying](#11-which-installed-apps-are-worth-trying)
12. [Termux: no patching needed](#12-termux-no-patching-needed)

## 1. The idea and why React Native

Re-theming an APK in general means: unpack it, change colours, pack it, sign it, install it. Where
the colours live decides how hard that is:

| App kind | Where colours live | Patchable? |
|---|---|---|
| Classic Android (XML views) | `res/values/colors.xml`, compiled into `resources.arsc` | Yes, with apktool |
| Jetpack Compose | Kotlin code, compiled to DEX bytecode | Hard: smali patching per colour |
| **React Native / Expo** | **String literals in `assets/index.android.bundle`** | **Yes, by swapping bytes** |
| Flutter | Compiled Dart (`libapp.so`) | Very hard |

React Native ships the whole UI as one JavaScript bundle. Modern Expo compiles it to **Hermes
bytecode**, but Hermes keeps plain ASCII string literals as raw bytes in a string table. A colour
written as `'#8a63d2'` in the source is still the seven bytes `#8a63d2` in the APK. Swap them for
another seven bytes (`#F21D43`) and nothing else in the file moves, so no offset or length in the
bytecode has to change.

The test subject was **MY(suru) BUS Passenger** (`com.mysurubus.passenger`): built by me with EAS,
not on the Play Store, a single APK (no splits), and nothing in it checks its own signature. The
source was used only afterwards as an answer key, never to make the change.

## 2. What was done, step by step

1. **Tools.** Checked for `adb` (installed), `java` / `keytool` (installed), and the Android SDK
   build tools (`~/Android/Sdk/build-tools/37.0.0` has `zipalign` and `apksigner`). apktool is not
   installed and was not needed.
2. **Found the app on the phone** (Infinix GT 20 Pro over USB):
   `adb shell pm list packages -3` → `com.mysurubus.passenger`, and `adb shell pm path` showed a
   single `base.apk`.
3. **Pulled it:** `adb pull <path>/base.apk` (72 MB).
4. **Scanned the bundle.** `frostapk.py scan` read `assets/index.android.bundle` out of the zip
   (2.2 MB, Hermes, magic bytes `c61fbc03c103191f`) and listed every `#rrggbb` it contains: 106
   distinct colours, most of them from libraries (icon sets, social brand colours).
5. **Picked the theme colours** out of that list: the app's dark theme is `#1e1e2f` background,
   `#2a2a40` cards, `#3c3c55` hover, `#8a63d2` / `#895fd8` accent and active tab, `#7d7dd4` inactive
   tab, `#b0b0c0` secondary text. Plus state colours (`#10b981`, `#3b82f6`, `#ef4444`), a violet
   `#8b5cf6`, and two purple tints written as `rgba(168, 85, 247, 0.1/0.15)`.
6. **Wrote a map** (`maps/mysuru-bus-passenger.toml`) from those to the Frost palette
   (`palette/frost.toml`).
7. **Patched.** `frostapk.py patch` rewrote the APK: same entries, same compression per entry, the
   bundle with its colours swapped, the old signature files removed. 13 swaps, all found.
8. **Signed.** `sign.sh`: `zipalign -p 4`, then `apksigner sign` with a new Frost key, then
   `apksigner verify`.
9. **Installed.** `adb install -r` refused (different signature), so the original was uninstalled
   and the Frost build installed. The app's data (login, theme choice) went with the uninstall.
10. **Checked.** The app launched, stayed in the foreground, no crash in `logcat`. The first
    screenshot was black only because the phone was dozing; after waking it, the app was in Frost.
11. **Moved into the repo** as `extras/android/`, with `apply.sh` to do steps 2 to 9 in one
    command, and the key moved out of the repo. A second full run through `apply.sh` installed as
    a normal update (same key now), keeping the app's data.

## 3. Problems hit and how each was solved

### Colours "missing" from the scan

The first scan didn't list `#1e1e2f` or `#3c3c55`, the two most important colours. They were in
the file:

```
b'ight-outline#1e1e2fffetchStopsTimeli'
b'al-community#3c3c551671417ef20e0bbc3'
```

**Hermes packs its strings end to end with no separator**, and **overlaps strings that share
bytes**. `#1e1e2fff` (the 8-digit form with alpha) and `fetchStopsTimeline` share the `f`; the
next string after `#3c3c55` starts with hex digits. The first matcher required "no more hex digits
after the colour", which can never be relied on here.

**Fix:** match exactly `#` + 6 hex digits and replace exactly those 7 bytes, whatever follows.
Because overlapping strings share the same bytes, `#1e1e2f` and `#1e1e2fff` both change together,
and an alpha suffix or the next string is never touched.

> **This fix was incomplete.** It assumed the shared bytes are always *after* the 7 colour bytes.
> They can be *inside* them: `#2a2a40` shared its `40` with the strings `"40"` and `"40%"`, so the
> first passenger build quietly turned them into `"1b"` and `"1b%"`. Section 10 has the real fix;
> the passenger app was rebuilt with it and installed as an update.

### The Hermes SHA-1 footer

A Hermes file ends with 20 bytes: the SHA-1 of everything before it. Changing any byte makes it
wrong. The patcher checks whether the original footer is a valid SHA-1 of the file, and if so
recomputes it after patching ("hermes sha1 footer: recomputed"). Whether the runtime checks it or
not, the file stays self-consistent.

### `rgba(...)` colours

Two purple tints were written as `rgba(168, 85, 247, 0.15)`. Frost red is `242, 29, 67`: one
character shorter. A `[raw]` section in the map swaps exact strings of the same length; the
missing character becomes an extra space (`rgba(242, 29,  67, 0.15)`), which React Native's colour
parser accepts.

### apksigner and the password file

`apksigner --ks-pass file:X --key-pass file:X` fails with "end of file reached": given the same
file twice, it reads the store password from line 1 and the key password from **line 2**. The key
password defaults to the store password, so `--key-pass` is simply left out.

### The splash screen stays white

The splash background (`#ffffff`) is a native Android resource, stored in `resources.arsc` as the
32-bit value `0xffffffff`, which appears **34,598 times** in that file. Swapping blind would break
the app. It needs apktool to decode resources by name (`splashscreen_background`); not done yet.

### Zip details that matter

- `resources.arsc` must stay **stored** (uncompressed) for apps targeting Android 11+, and native
  `.so` files usually are too. The patcher copies each entry with its original compression.
- The old v1 signature files in `META-INF/` (`*.SF`, `*.RSA`, `MANIFEST.MF`) are dropped;
  apksigner writes new v2/v3 signatures. Other `META-INF/` files (Kotlin service files) are kept.
- `zipalign -p 4` aligns stored entries so Android can map them straight from the APK.

## 4. The files

In the repo, `extras/android/`:

| File | What it does |
|---|---|
| `frostapk.py` | `scan app.apk`: lists every `#rrggbb` in the bundle with a count, and whether it is Hermes or plain JS. `patch app.apk map.toml out.apk`: writes an unsigned APK with the colours swapped. |
| `sign.sh` | `sign.sh in.apk out.apk`: zipalign + sign with the Frost key (made on first run) + verify. |
| `apply.sh` | `apply.sh <package> <map.toml> [--replace]`: pull from the phone, patch, sign, install. |
| `maps/mysuru-bus-passenger.toml` | The passenger app's map. |
| `maps/steam.toml` | Steam's map: 41 colours, 8 `rgb()` strings, and two donor reds (section 10). |

Outside the repo, `~/.local/share/glass-theme/android/` (never committed):

| File | What it is |
|---|---|
| `frost-test.jks` | The signing keystore (private key + certificate). |
| `frost-test.pass` | Its password, generated randomly. Mode 600. |
| `<package>/<package>-orig.apk` | The original APK, from the first pull. Never overwritten. |
| `<package>/<package>-frost.apk` | The latest Frost build. |

## 5. Using it

Phone connected with USB debugging on (`adb devices` shows it).

```bash
# 1. find the package
adb shell pm list packages -3 | grep -i <name>

# 2. see its colours (pull it once to look)
adb pull "$(adb shell pm path <package> | cut -d: -f2 | tr -d '\r')" /tmp/app.apk
python3 -I extras/android/frostapk.py scan /tmp/app.apk

# 3. write extras/android/maps/<app>.toml (section 6)

# 4. first time: replaces the original, WIPES THE APP'S DATA
extras/android/apply.sh <package> extras/android/maps/<app>.toml --replace

# 5. any time after (changed the map, changed the palette): an ordinary update, data kept
extras/android/apply.sh <package> extras/android/maps/<app>.toml
```

`apply.sh` always patches the **original** APK it saved on the first run, never the Frost build on
the phone, so running it again starts clean each time.

## 6. Writing a colour map

```toml
[map]
"#1e1e2f" = "#0b0b0e"   # what it is in the app -> Frost name
"#8a63d2" = "#F21D43"

[raw]
"rgba(168, 85, 247, 0.1)" = "rgba(242, 29,  67, 0.1)"
```

- `[map]`: 6-digit hex on both sides; matching ignores case. An 8-digit colour in the app
  (`#8a63d2ff`) keeps its alpha.
- `[raw]`: any exact string, but the replacement must be the **same length** (pad with spaces).
- Hermes stores each string once, so one swap changes the colour everywhere the app uses it,
  including in any library that uses the same colour. Pick the app's own colours, not generic ones
  like `#ffffff` or `#000000`.
- How to tell the theme colours from library noise: dark, close-together greys/navies are the
  backgrounds; a saturated colour that isn't a known brand colour (Facebook `#4267b2`, WhatsApp
  `#075e54`) is the accent. The patch output lists what was found, and anything in the map that
  wasn't.
- **Better: read the colours off the screen.** Screenshot the original app
  (`adb exec-out screencap -p > shot.png`), count its most common pixel colours, and match them
  to the bundle's colours. That's how Steam's background (`#2a2c34`) and inputs (`#1f2127`) were
  found, when the bundle's colour strings carried no hint of what they're for.
- `scan` marks colours that `(shares bytes)` with other strings. Those still work most of the time
  (section 10), but if the patch says it skipped one, add a **donor**: map a clean colour (one
  without the mark, that the app doesn't visibly use) to the exact same Frost colour, and the
  blocked colour's string gets pointed at it.

The mapping used for the passenger app:

| App colour | Role | Frost |
|---|---|---|
| `#1e1e2f` | main background | `#0b0b0e` obsidian |
| `#2a2a40` | cards, tables | `#16161b` surface, through the donor `#cb2027` (section 10) |
| `#3c3c55` | row hover | `#1e1f24` raised |
| `#8a63d2`, `#895fd8` | accent, active tab | `#F21D43` Frost red |
| `#7d7dd4` | inactive tab | `#2a2a31` line |
| `#b0b0c0` | secondary text | `#9A9AA6` muted |
| `#8b5cf6` | violet highlight | `#ff5c78` soft red |
| `#10b981`, `#3b82f6`, `#ef4444` | success, info, danger | `#4ade80`, `#60a5fa`, `#ff5c5c` |
| `rgba(168, 85, 247, …)` | purple tints | `rgba(242, 29,  67, …)` |

The light theme was left alone: Frost is dark only.

## 7. The signing key

### Why apps are signed at all

Android identifies an app by **package name + signing certificate**. Every APK must be signed, and
Android only installs an APK **over** an existing app if both are signed by the same key. That is
what stops anyone from pushing a fake "update" to your banking app.

A signature has two halves:

- the **certificate** (public): copied into every APK it signs. Anyone can read it.
- the **private key**: needed to make a new signature. It is **never** in the APK and can't be
  worked out from it.

### Why the first install needed an uninstall

The original passenger app was signed by **the developer's key** (here, the keystore EAS keeps for
the Expo project). Patching changes the APK's contents, which breaks that signature, and only the
holder of that key can re-sign it the same way. The Frost build is signed with a different key, so
Android sees "same package, different signer" and refuses to update. The only way in is to
uninstall the original first, and uninstalling deletes the app's data.

For this app specifically there is a way round that: since it's my own EAS project,
`eas credentials` can download its real keystore, and signing the Frost build with that key would
install as a normal update. For anyone else's app that's impossible, so the Frost key is the
general answer.

### What the Frost key is for, now that the app is installed

The app **on the phone does not need the key** to keep working. It's signed, installed, and will
run forever exactly as it is.

The key matters for **every Frost build after this one**:

- Changing `palette/frost.toml` (a new red, a lighter surface) and re-applying.
- Fixing or extending a map (a colour that was missed, the splash screen once apktool is in).
- Any improvement to the patcher itself.

Each of those makes a new APK. Signed with **the same key**, it installs as an update: one
command, data kept. That's what step 5 in section 5 relies on.

### What happens if the key is lost

- Nothing happens to what's installed. Every Frost app keeps working.
- The next build has to be signed with a new key, which Android treats as a different signer. So
  every Frost app has to be **uninstalled and reinstalled once more**, losing its data again
  (logins, settings, history), just like the first time.
- After that, the new key is the one to keep.

`sign.sh` makes a new key automatically if none is found, so a lost key shows up as
`adb install -r` failing with a signature mismatch.

### What the key does *not* need to be kept for

- **Reinstalling after a factory reset or on a new phone:** just install the saved
  `<package>-frost.apk` (or run `apply.sh … --replace`). On an empty phone there's nothing to match,
  so any key works.
- **Going back to the original:** uninstall, then install the saved `-orig.apk`, which still carries
  the developer's signature (section 9).

### What happens if someone else gets it

They could sign an APK that your phone would accept as an update to your Frost apps, if they could
also get it onto the phone (adb access, or you installing a file they give you). It can't touch
Play Store apps or anything signed by someone else. The risk is small, but treat it like an SSH
key:

- it lives outside the repo, in `~/.local/share/glass-theme/android/`, mode 600, and is never
  committed;
- the `.jks` and the `.pass` file together are the secret; one without the other is useless.

### Details of this key

| | |
|---|---|
| Keystore | `~/.local/share/glass-theme/android/frost-test.jks`, alias `frost` |
| Algorithm | RSA 2048, signatures SHA384withRSA |
| Subject | `CN=Frost Test` |
| Valid | 22 Nov 2026 to 9 Apr 2054 (10,000 days) |
| Certificate SHA-256 | `82:DD:E6:91:6F:0F:55:0E:71:A1:B9:BB:A7:BF:4D:2D:F4:78:F5:5C:53:BC:DD:BC:A8:15:F3:55:D0:33:F2:F0` |

The SHA-256 is the public certificate's fingerprint, safe to share; it identifies the key. To check
an installed app is signed by it:

```bash
adb shell pm path <package>                        # find the APK
apksigner verify --print-certs <the pulled apk>    # compare the SHA-256 digest
```

### Backing it up

Copy both files somewhere safe and private (an encrypted backup or a password manager's file
attachments, not a public repo or cloud folder shared with anyone):

```bash
tar czf frost-android-key.tgz -C ~/.local/share/glass-theme android/frost-test.jks android/frost-test.pass
```

Restore by putting them back in `~/.local/share/glass-theme/android/`.

If the key ever needs replacing on purpose, Android 9+ supports **key rotation** (APK signature
scheme v3): `apksigner rotate` creates a lineage from the old key to the new one, and builds signed
with that lineage update apps signed by the old key. That needs the old key too, which is one more
reason to keep it.

## 8. Limits

- **React Native / Expo only** for now: colours must be string literals in the bundle.
- **Single APKs only.** Play Store installs are usually split (`base.apk` + `split_config.*.apk`);
  all splits would have to be re-signed with the same key (or merged). `apply.sh` refuses splits.
- **Native colours aren't touched:** splash screen, status bar, navigation bar, app icon background
  (`resources.arsc`). That needs apktool.
- **Colours computed at runtime** (from numbers, `interpolate`, generated shades) can't be swapped.
- **Apps that check their own signature** (banking, payments, Play Integrity, Google sign-in or
  Firebase tied to the developer's key) will refuse to run or lose features after re-signing.
- **No more updates** from the original source: a store or EAS update would be signed with the
  developer's key and refused, and would undo the theme anyway.
- **Hermes bytecode version 96** is the one checked. Another version with a different header
  layout is detected (the string table won't line up) and refused rather than guessed.
- **Light themes** are not mapped (Frost is dark only). If an app was switched to light mode, the
  Frost colours won't show until it's switched to dark.

## 9. Going back

```bash
adb uninstall <package>          # wipes the app's data again
adb install ~/.local/share/glass-theme/android/<package>/<package>-orig.apk
```

The original APK still carries the developer's signature, so after this, normal updates from the
developer work again.

## 10. Round two: Steam, and the shared-bytes problem

The second test was an app I didn't build: **Steam** (`com.valvesoftware.android.steam.community`,
v3.10.14 from the Play Store), chosen from the survey in section 11. It was already signed out on
this phone, so the uninstall cost nothing but the sign-in screen.

### How Steam's colours were found

The bundle is 15.7 MB of Hermes with 171,557 strings. Steam's design-system colours sit in one
sorted run (`#00000000#00000070…#fef2f2`), with no names attached, so the strings alone don't say
what's a background. A screenshot of the original sign-in screen, counted by pixel, did:

| On screen | Pixels | In the bundle | Role |
|---|---|---|---|
| `#2a2c34` | 1.7 M | `#2a2c34` | page background |
| `#1f2127` | 506 k | `#1f2127` | banner, input fields |
| `#206cad` | 137 k | (none: a blue drawn at reduced opacity) | Sign in button |
| `#dfe3e6` | 29 k | `#dfe3e6` | text |
| `#8b929a` | 3.9 k | `#8b929a` | muted text |

From there the map sorts Steam's greys dark to light onto obsidian, surface, raised, line and dim;
its blues onto Frost red, soft red and deep red; plus eight `rgb()`/`rgba()` strings
(`rgb(16, 17, 20)` → `rgb(11, 11, 14)` and so on).

### The problem: colours that share bytes with other strings

The first patch of Steam found that **91 of its 173 colours share bytes with other strings**, and
not only after the colour:

| Colour | Shares bytes with |
|---|---|
| `#1A97FF` | `AuthenticationSupport.GetTokenHistory#1` (its `#1`) and `Failed to load the family invite.` (its `F`) |
| `#1849A9` | `Authentication.RevokeToken#1` (its `#1`) |
| `#2F343E` | `Enable HEVC (H.265) video codec` (its `E`) |
| `#1F2127` | `AccountPrivacy.GetCookiePreferences#1` (its `#1`) and `7` / `7.28.3` (its `7`) |
| `#333842` | `#333` (another colour) and `33` |
| `#2a2a40` (passenger) | `40` and `40%` |

Hermes overlaps any string whose bytes happen to appear inside another, to save space. Writing a
Frost colour over `#1A97FF` would have changed Steam's API method name to
`GetTokenHistory#F` (a call to Valve's servers that would then fail) and the message to
`3ailed to load…`. In the passenger app it already had: `"40%"` had become `"1b%"`.

### The fix: read the string table

`frostapk.py` now parses the Hermes **string table** (checked on bytecode version 96): after the
128-byte header come the function headers, string kinds and identifier hashes, then one 4-byte
entry per string (`utf16:1 | offset:23 | length:8`, with an overflow table for long ones), then the
string bytes. The parse is checked by making sure the last string ends exactly where the header
says the storage ends.

With exact string boundaries, for each colour occurrence the patcher knows which strings cover it
**completely** (the colour string itself, or a bigger string like inline HTML that contains the
colour: those should change) and which only **partly** (they share bytes for something else).
For the partly-covering ones it tries, in order:

1. **Nothing to do** if the shared byte keeps its value (`rgb(18, 18, 18)` shares only its leading
   `r` with Danish "Specielle handlinger", and `r` stays `r`).
2. **Move the other string.** If an identical copy of it exists elsewhere in the file, its table
   entry is repointed there, and the colour's bytes are free (`"40"`, `"7"`, `"33"` all moved).
3. **Keep the shared digits** and use the closest colour that has them. The whole target is
   shifted lighter or darker first, so a grey stays grey: `#1F2127` has to keep its `7`, so
   `#16161b` becomes `#121217`. Used only if it's within 12 of the target.
4. **Use a donor.** Point the colour's *own* table entry at another colour that the map writes as
   exactly the target. Steam's blues all share their `#1` with method names, so the map also turns
   Steam's unused Tailwind reds `#dc2626` → `#F21D43` and `#7f1d1d` → `#7a1024`, and the seven
   blue strings now point at those bytes. The blue bytes themselves (and the method names) are
   untouched.
5. Otherwise the step-3 colour if within 40, else **skip** and say why.

Then a **verification pass** reads every one of the 171,557 strings back through the new table and
compares it with the original. Only strings that contain a mapped colour may differ; anything else
and the patch is refused. Steam: 50 strings changed, all colours. Passenger: 15.

### Result

Steam installed (after `--replace`) and launched without errors: obsidian background, surface
inputs, Frost red Sign in button (screenshots at the top). The passenger app was rebuilt with the
same rules (cards through a Pinterest-red donor `#cb2027`, never shown in the app) and installed
as an update, which also put `"40"` and `"40%"` back.

Things not checked yet: Steam's screens after signing in (store, library, chat), and the Steam
Guard screens. Some of Steam's UI is web views, which this doesn't reach.

## 11. Which installed apps are worth trying

Surveyed on the phone (Infinix GT 20 Pro) without pulling every APK: `pm list packages -3 -i`
gives the installer, `pm path` the split count, and the phone's own `unzip -l` shows whether an APK
has `assets/index.android.bundle` (React Native) or `libflutter.so` (Flutter).

- 229 user apps, **203 from the Play Store**: **20 React Native**, 19 Flutter (out of reach).
- For the React Native ones, the base APK was pulled and its bundle and DEX checked for Play
  Integrity, SafetyNet, root detection (RootBeer, JailMonkey) and in-app billing.

| App | APKs | Checks found | Verdict |
|---|---|---|---|
| **Steam** | 1 | none | **Done** (section 10) |
| Wall Chess, TruScholar | 4, 10 | none / billing | Good next, once `apply.sh` re-signs splits |
| Fulltrack, SaveInsta | 4 | billing | Possible; purchases may break |
| Unstop (dare2compete) | 11 | none | Only 12 colour strings: its theme isn't hex literals |
| Chess.com, BuyHatke | 4 | Play Integrity | May refuse to run re-signed |
| Delhivery | 4 | Play Integrity, RootBeer, JailMonkey | Skip |
| BHIM UPI, mAadhaar, MyJio, JioCloud, Ola, Zepto, EatClub, Dream11 | | | **Never**: money, ID or payments |
| Discord | 11 | | Skip: modified clients are against its terms |

Re-signing is never invisible to an app: anything that checks its signature, or a server that
checks the app's attestation, can tell. Only patch apps where nothing of value rides on that.

## 12. Termux: no patching needed

Termux is the one app here that must **not** be patched: Termux, Termux:API, Termux:Boot,
Termux:Widget and Termux:GUI share one signature and one Linux user ID (`sharedUserId`), so
re-signing Termux means re-signing and reinstalling all five, which wipes Termux's home: every
package, dotfile and script.

It doesn't need it. Almost everything on a Termux screen is terminal cells, and Termux reads their
colours and font from `~/.termux/`. So Frost for Termux is three files, the same palette kitty and
Konsole get from `extras/terminal`:

| File | What Frost puts there |
|---|---|
| `colors.properties` | `background` obsidian `#0b0b0e`, `foreground` text `#ECECF1`, `cursor` Frost red, `color0`–`color15` the Frost ANSI colours. Generated from `palette/frost.toml`. |
| `font.ttf` | JetBrains Mono Nerd Font Mono (the kitty font; the Nerd glyphs keep prompt icons working), copied from the laptop if it's installed. |
| `termux.properties` | Only four keys set, the rest of the file (your extra-keys row) left alone: `use-black-ui = true` (black drawer, menus, dialogs), `terminal-cursor-style = bar` and `terminal-cursor-blink-rate = 600` (the thin blinking beam, like kitty), `terminal-margin-horizontal = 6`. |

Android doesn't let adb write into another app's private folder (`run-as` only works on debuggable
apps), so it's two steps:

```bash
extras/android/termux/install.sh       # laptop: build, push to /sdcard/Download/frost-termux/
```

```bash
bash /sdcard/Download/frost-termux/apply.sh            # in Termux: apply and reload
bash /sdcard/Download/frost-termux/apply.sh --revert   # in Termux: put back what was there
```

`apply.sh` saves your own three files to `~/.termux/frost-backup/` on its first run and never
overwrites that backup, so `--revert` restores exactly what you had, even after re-applying. If
Termux can't read `/sdcard`, it says so: run `termux-setup-storage` once and allow it.

Done on this phone (Termux 0.118.3 from GitHub): the colours, font, margin and black UI applied
at once through `termux-reload-settings`. The bar cursor shows in new sessions. After a change to
`palette/frost.toml`, run both steps again.
