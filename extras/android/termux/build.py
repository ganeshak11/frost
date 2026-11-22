#!/usr/bin/env python3
"""Frost for Termux: colors.properties from palette/frost.toml.

Termux draws almost everything as terminal cells, so its colour file is the
theme: background, text, cursor and the 16 ANSI colours, the same ones kitty
and Konsole get from extras/terminal. Writes build/termux/colors.properties.
"""
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "palette"))
from frost_palette import ANSI, P  # noqa: E402

OUT = REPO / "build" / "termux"


def colors():
    lines = [
        "# Frost for Termux, generated from palette/frost.toml by",
        "# extras/android/termux/build.py. Don't edit: change the palette and rebuild.",
        f"background={P.obsidian}",
        f"foreground={P.text}",
        f"cursor={P.red}",
        "",
    ]
    lines += [f"color{i}={c}" for i, c in enumerate(ANSI)]
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "colors.properties").write_text(colors())
    print(OUT / "colors.properties")
