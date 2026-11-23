#!/usr/bin/env python3
"""frost_commons.py <commons checkout> : put Frost into Fossify's shared library.

Every Fossify app takes its look from org.fossify:commons (colours, the base
theme, dialogs, defaults), so Frost goes in there once and each app is rebuilt
against it. Edits are made by pattern, not a diff, so the same script works on
every commons release the apps pin (6.1.x and 7.1.x).

What changes, matching Frost Mobile (FrostTheme.kt):
  - default colours: obsidian #0B0B0E background, #F2F2F5 text, Frost red
    #F21D43 primary/accent; the "Dark" preset uses the same obsidian;
  - Material You (system colours) off by default, so the Frost colours show
    on a fresh install without touching Settings;
  - Rufscript for all text (copied in by build.sh as res/font/rufscript.ttf);
  - dialogs and popups rounded to 18dp like Frost's glass panels;
  - widgets on Frost glass (#B3121216) with red text.
The colour pickers in each app still work, so anything can be changed later.
"""
import re
import sys
from pathlib import Path

root = Path(sys.argv[1]) / "commons/src/main"
res = root / "res"
problems = []


def edit(path, pattern, repl, count=1, flags=0):
    p = root / path if not str(path).startswith("res/") else res / str(path)[4:]
    text = p.read_text()
    new, n = re.subn(pattern, repl, text, count=count, flags=flags)
    if n == 0:
        problems.append(f"{path}: no match for {pattern!r}")
        return
    p.write_text(new)


def colour(name, value):
    edit("res/values/colors.xml", rf'(<color name="{name}">)[^<]+(</color>)', rf"\g<1>{value}\g<2>")


# Colours
colour("color_primary", "#FFF21D43")
colour("color_primary_dark", "#FFB8122F")
colour("theme_dark_text_color", "#FFF2F2F5")
colour("theme_dark_background_color", "#FF0B0B0E")
colour("default_widget_bg_color", "#B3121216")
colour("divider_grey", "#1FFFFFFF")
colour("activated_item_foreground", "#38F21D43")

# Material You off by default
edit("kotlin/org/fossify/commons/helpers/BaseConfig.kt",
     r"(prefs\.getBoolean\(IS_SYSTEM_THEME_ENABLED, )isSPlus\(\)\)", r"\g<1>false)")

# Rufscript everywhere: the base app theme and the core theme
for style in ("AppTheme.Base", "AppTheme.Base.Core", "AppTheme.Base.System"):
    edit("res/values/styles.xml",
         rf'(<style name="{re.escape(style)}" parent="[^"]+">)',
         r'\g<1>\n        <item name="fontFamily">@font/rufscript</item>'
         r'\n        <item name="android:fontFamily">@font/rufscript</item>')

# Rounder dialogs, popups and sheets (Frost panel radius 18)
edit("res/values/dimens.xml", r'(<dimen name="material_dialog_corner_radius">)[^<]+(</dimen>)', r"\g<1>18dp\g<2>")
for d in ("top_popup_menu_bg_dark", "top_popup_menu_bg_light", "black_dialog_background", "dialog_bg"):
    edit(f"res/drawable/{d}.xml", r'android:radius="[^"]+"', 'android:radius="18dp"')

# Frost theme as the fallback for colours that aren't in Fossify's palette
# (our #F21D43 isn't), instead of Fossify green, so switches/cursors are red too
edit("res/values/styles.xml", r'(<style name="AppTheme.Base.Core" parent=)',
     '<style name="AppTheme.Frost_core" parent="AppTheme.Base.Core">\n'
     '        <item name="colorPrimary">@color/color_primary</item>\n'
     '        <item name="colorPrimaryDark">@color/color_primary_dark</item>\n'
     '        <item name="colorAccent">@color/color_primary</item>\n'
     '    </style>\n\n    \\g<1>')
edit("kotlin/org/fossify/commons/extensions/Activity-themes.kt",
     r"else -> R\.style\.AppTheme_Green_900_core", "else -> R.style.AppTheme_Frost_core")

# ---- Glass ---------------------------------------------------------------
# FrostGlass.kt: the glass constants and the tile decoration for lists
glass_dir = root / "kotlin/org/fossify/commons/frost"
glass_dir.mkdir(parents=True, exist_ok=True)
(glass_dir / "FrostGlass.kt").write_text((Path(__file__).parent / "FrostGlass.kt").read_text())

# The wallpaper behind every screen. windowShowWallpaper alone isn't enough:
# with an opaque windowBackground Android makes the window surface opaque and
# the wallpaper never shows, so the window background itself is the
# translucent dim (same as FrostGlass.DIM).
edit("res/values/colors.xml", r"(</resources>)",
     '    <color name="frost_window_dim">#B80B0B0E</color>\n\\g<1>')
for style in ("AppTheme.Base", "AppTheme.Base.Core"):
    edit("res/values/styles.xml", rf'(<style name="{re.escape(style)}" parent="[^"]+">)',
         r'\g<1>\n        <item name="android:windowShowWallpaper">true</item>'
         r'\n        <item name="android:windowBackground">@color/frost_window_dim</item>')

# Screens are transparent (RGB kept, so contrast maths still sees obsidian)...
edit("kotlin/org/fossify/commons/extensions/Context-styling.kt",
     r"(fun Context\.getProperBackgroundColor\(\) = when \{\s*isDynamicTheme\(\) -> [^\n]+\n\s*else -> )baseConfig\.backgroundColor",
     r"\g<1>(baseConfig.backgroundColor and 0x00FFFFFF)")
# ...and the window under them is the dimmed wallpaper
edit("kotlin/org/fossify/commons/activities/BaseSimpleActivity.kt",
     r"window\.decorView\.setBackgroundColor\(color\)",
     "window.decorView.setBackgroundColor(if (android.graphics.Color.alpha(color) == 0) "
     "org.fossify.commons.frost.FrostGlass.DIM else color)")
# Scrolled top bar: dark glass instead of a solid red slab
edit("kotlin/org/fossify/commons/extensions/Context-styling.kt",
     r"(fun Context\.getColoredMaterialStatusBarColor\(\): Int \{.*?else -> )getProperPrimaryColor\(\)",
     r"\g<1>org.fossify.commons.frost.FrostGlass.BAR", flags=re.S)
# Bottom sheets stay solid obsidian (they float over content)
edit("kotlin/org/fossify/commons/fragments/BaseBottomSheetDialogFragment.kt",
     r"applyColorFilter\(context\.getProperBackgroundColor\(\)\)",
     "applyColorFilter(context.getProperBackgroundColor() or -0x1000000)")
# Glass tiles on every list and grid
edit("kotlin/org/fossify/commons/views/MyRecyclerView.kt",
     r"(    init \{\n)", r"\g<1>        org.fossify.commons.frost.FrostGlass.attach(this)\n")

if problems:
    print("frost_commons: some edits did not apply (older/newer commons?):", *problems, sep="\n  ")
print("frost_commons: done")
