#!/usr/bin/env python3
"""frostapk: re-colour a React Native APK with the Frost palette, no source needed.

React Native ships its UI as assets/index.android.bundle, plain JS or Hermes
bytecode. Colours are string literals in it ("#8a63d2"), so they can be swapped
for another string of the same length in place without moving anything else.

  frostapk.py scan  app.apk                 # every colour string in the bundle
  frostapk.py patch app.apk map.toml out.apk

map.toml:
  [map]  "#8a63d2" = "#F21D43"     # 6-digit hex both sides, case-insensitive;
                                   # an 8-digit "#8a63d2ff" keeps its alpha
  [raw]  "rgb(16, 17, 20)" = "rgb(11, 11, 14)"   # exact strings, same length

The output is unsigned; sign.sh does zipalign + apksigner.

Hermes packs strings end to end and lets them share bytes: in Steam, "#1A97FF"
shares its "#1" with the API method name "...GetTokenHistory#1" and its "F" with
"Failed to load...". Changing a shared byte silently changes the other string.
So for Hermes the patcher reads the bytecode's own string table and, for every
colour, finds the strings that only partly cover it. Then, in order:
  1. a shared byte that keeps its value is fine;
  2. move the other string to an identical copy elsewhere (repoint its entry);
  3. keep the shared digits and use the nearest colour to the target (whole
     colour shifted lighter/darker, so greys stay grey), if it's within 12;
  4. point the colour's own string entry at another colour the map writes as
     exactly the same target (a "donor", e.g. map a clean "#dc2626" to Frost red);
  5. else the nearest colour from step 3 if within 40, else skip and say so.
Afterwards every string in the table is compared with the original, and the
patch is refused if anything but a colour string changed.
"""
import bisect
import hashlib
import re
import struct
import sys
import tomllib
import zipfile
from collections import Counter

BUNDLE = "assets/index.android.bundle"
HERMES_MAGIC = bytes.fromhex("c61fbc03c103191f")
HEX = re.compile(rb"#[0-9A-Fa-f]{6}")
COLOUR = re.compile(r"#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?")


# ---------------------------------------------------------------- Hermes

def _align(x):
    return (x + 3) & ~3


def hermes_table(d):
    """Parse a Hermes file's string table.

    Layout after the 128-byte header, each section 4-aligned: small function
    headers (16 B each), string kinds, identifier hashes, the small string table
    (u32: utf16:1 | offset:23 | length:8; length 255 = look in the overflow
    table), the overflow table (u32 offset, u32 length), then string storage.
    Checked on bytecode version 96.

    Returns (base, storage_size, entries) with entries as
    [start, length, utf16, where] and `where` the byte position of the field
    holding this string's offset ("small" entries pack it in bits 1..23).
    """
    ver, = struct.unpack_from("<I", d, 8)
    f = struct.unpack_from("<20I", d, 32)
    nfunc, nkind, nident, nstr, nover, storage = f[2], f[3], f[4], f[5], f[6], f[7]
    p = _align(128 + nfunc * 16)
    p = _align(p + nkind * 4)
    p = _align(p + nident * 4)
    small = p
    over = p = _align(p + nstr * 4)
    base = _align(p + nover * 8)
    out = []
    for i in range(nstr):
        e, = struct.unpack_from("<I", d, small + 4 * i)
        utf16, off, ln = e & 1, (e >> 1) & 0x7FFFFF, e >> 24
        where = ("small", small + 4 * i)
        if ln == 255:
            where = ("over", over + 8 * off)
            off, ln = struct.unpack_from("<II", d, over + 8 * off)
        out.append([base + off, ln * 2 if utf16 else ln, utf16, where])
    end = max(o + n for o, n, _, _ in out) - base
    if end != storage:
        sys.exit(f"Hermes v{ver}: string table doesn't line up ({end} != {storage}); "
                 "this bytecode version isn't supported")
    return base, storage, out


def repoint(d, base, entry, new_start):
    """Point a string table entry at an identical copy of its bytes elsewhere."""
    kind, pos = entry[3]
    rel = new_start - base
    if kind == "small":
        if rel >= 1 << 23:
            return False
        e, = struct.unpack_from("<I", d, pos)
        e = (e & ~(0x7FFFFF << 1)) | (rel << 1)
        struct.pack_into("<I", d, pos, e)
    else:
        struct.pack_into("<I", d, pos, rel)
    entry[0] = new_start
    return True


def windows(d, base, storage, entries, targets):
    """Every place in string storage where a target string occurs, with the
    strings that only partly cover it: {start: (text, [partial entries])}.

    A string that covers the whole occurrence (the colour string itself, or a
    bigger string such as inline HTML that contains it) changes along with it,
    which is what we want. A string that covers only part of it shares those
    bytes for something else ("#1A97FF" + "Failed..." sharing the "F")."""
    found = {}
    region = bytes(d[base:base + storage])
    for t in targets:
        tb = t.encode()
        for m in re.finditer(re.escape(tb), region, re.I):
            found[base + m.start()] = (region[m.start():m.end()].decode("latin-1"), [])
    if not found:
        return found
    starts = sorted(found)
    for e in entries:
        o, n = e[0], e[1]
        if n == 0:
            continue
        i = bisect.bisect_right(starts, o - 1 - 64)  # windows are <= 64 long
        while i < len(starts) and starts[i] < o + n:
            w = starts[i]
            wl = len(found[w][0])
            if o < w + wl and o + n > w and not (o <= w and o + n >= w + wl):
                found[w][1].append(e)
            i += 1
    return found


def _rgb(h):
    return [int(h[i:i + 2], 16) for i in (1, 3, 5)]


def fit(target, orig, pinned):
    """The colour nearest `target` that keeps orig's characters at `pinned`.

    Tries the target shifted lighter or darker as a whole (keeps a grey grey,
    a red red) and, per channel, the value closest to it that agrees with the
    pinned hex digits. Returns (colour, tint error, shift)."""
    t = _rgb(target)
    best = None
    for k in range(-48, 49):
        want = [min(255, max(0, c + k)) for c in t]
        chans, err = [], 0
        for ch in range(3):
            hi_i, lo_i = 1 + 2 * ch, 2 + 2 * ch
            his = [int(orig[hi_i], 16)] if hi_i in pinned else range(16)
            los = [int(orig[lo_i], 16)] if lo_i in pinned else range(16)
            v = min((h * 16 + l for h in his for l in los), key=lambda v: abs(v - want[ch]))
            chans.append(v)
            err = max(err, abs(v - want[ch]))
        score = err * 4 + abs(k)
        if best is None or score < best[0]:
            best = (score, chans, err, k)
    _, chans, err, k = best
    s = list("#%02x%02x%02x" % tuple(chans))
    for i in pinned:
        s[i] = orig[i]  # same digit, original case
    return "".join(s), err, k


def patch_hermes(data, mapping, raw, hits, notes):
    d = bytearray(data)
    base, storage, entries = hermes_table(bytes(d))
    hexes = {k for k in mapping}
    found = windows(d, base, storage, entries, list(hexes) + list(raw))
    busy = set()
    for w, (text, _) in found.items():
        busy.update(range(w, w + len(text)))
    region = bytes(d[base:base + storage])

    def relocate(e):
        """Move a string that shares bytes to an identical copy elsewhere."""
        if e[2]:
            return False
        want = bytes(d[e[0]:e[0] + e[1]])
        i = region.find(want)
        while i != -1:
            s = base + i
            if s != e[0] and not any(b in busy for b in range(s, s + e[1])):
                return repoint(d, base, e, s)
            i = region.find(want, i + 1)
        return False

    exact = {}    # final colour text (lower) -> a window that now reads exactly that
    blocked = []  # (window, text, target) that couldn't be written in place
    for w, (text, partial) in sorted(found.items()):
        key = text.lower() if text.lower() in hexes else text
        new = mapping.get(key) if key in hexes else raw.get(key)
        if new is None:
            continue
        # Bytes another string shares are fine if they don't change.
        overlap = lambda: sorted({b - w for e in partial if e not in moved
                                  for b in range(max(w, e[0]), min(w + len(text), e[0] + e[1]))
                                  if text[b - w].lower() != new[b - w].lower()})
        moved = []
        if overlap():
            moved = [e for e in partial if relocate(e)]
        pinned = overlap()
        if moved:
            notes.append(f"{text}: moved {len(moved)} overlapping string(s) to another copy")
        if key in hexes:
            fitted, err, shift = (new, 0, 0) if not pinned else fit(new, text, pinned)
            if fitted.lower() != new.lower():
                if err > 6 or abs(shift) > 12:
                    # Too far off to write in place; try a donor below first.
                    blocked.append((w, text, new, fitted if err <= 6 and abs(shift) <= 40 else None))
                    continue
                notes.append(f"{text}: digits {pinned} shared, using {fitted} for {new}"
                             + (f" ({'lighter' if shift > 0 else 'darker'} by {abs(shift)})" if shift else ""))
            else:
                exact.setdefault(new.lower(), w)
            d[w:w + 7] = fitted.encode()
        else:
            if pinned:
                notes.append(f"skipped raw {text!r}: shares bytes with other strings")
                continue
            d[w:w + len(text)] = new.encode()
        hits[key] += 1

    # Last resort for a colour whose own bytes must stay (Steam's "#1A97FF"
    # shares "#1" with an API method name): leave those bytes alone and point
    # the colour's string entry at another colour already written as exactly
    # the target, e.g. a "#dc2626" mapped to the same Frost red.
    by_start = {}
    for e in entries:
        by_start.setdefault(e[0], []).append(e)
    for w, text, new, fallback in blocked:
        mine = [e for e in by_start.get(w, []) if e[1] == 7 and not e[2]]
        donor = exact.get(new.lower())
        if mine and donor is not None and all(repoint(d, base, e, donor) for e in mine):
            notes.append(f"{text}: its bytes are shared, so its string now points at another "
                         f"colour written as {new}")
            hits[text.lower()] += 1
        elif fallback:
            d[w:w + 7] = fallback.encode()
            notes.append(f"{text}: digits shared and no donor for {new}; using {fallback}")
            hits[text.lower()] += 1
        else:
            notes.append(f"skipped {text}: its digits are shared with other strings and no "
                         f"colour in the map is written as exactly {new} to point it at "
                         f"(map a clean colour to {new} to fix)")
    return bytes(d)


def verify_hermes(before, after, mapping, raw, notes):
    """Every string must read the same as before, except strings that contain a
    colour (or raw string) we meant to change. Stops the patch otherwise."""
    _, _, old = hermes_table(before)
    _, _, new = hermes_table(after)
    keys = [k.encode() for k in mapping] + [k.encode() for k in raw]
    changed, bad = 0, []
    for a, b in zip(old, new):
        sa, sb = before[a[0]:a[0] + a[1]], after[b[0]:b[0] + b[1]]
        if sa == sb:
            continue
        changed += 1
        if not any(k in sa.lower() or k in sa for k in keys):
            bad.append(sa[:60])
    if bad:
        sys.exit(f"refusing: {len(bad)} unrelated string(s) would change, e.g. {bad[:5]}")
    notes.append(f"verified: {changed} string(s) changed, all of them colour strings")


def scan_hermes(data):
    base, storage, entries = hermes_table(data)
    region = data[base:base + storage]
    cols = Counter(m.group(0).decode().lower() for m in HEX.finditer(region))
    found = windows(bytearray(data), base, storage, entries, list(cols))
    shared = {t.lower() for t, p in found.values() if p}
    return cols, shared


# ---------------------------------------------------------------- commands

def read_bundle(apk):
    with zipfile.ZipFile(apk) as z:
        data = z.read(BUNDLE)
    return data, data[:8] == HERMES_MAGIC


def scan(apk):
    data, hermes = read_bundle(apk)
    print(f"{BUNDLE}: {len(data):,} bytes, {'hermes' if hermes else 'js'}")
    if hermes:
        cols, shared = scan_hermes(data)
        for col, n in cols.most_common():
            print(f"{n:5}  {col}{'  (shares bytes)' if col in shared else ''}")
    else:
        counts = Counter(m.group(0).decode().lower() for m in HEX.finditer(data))
        for col, n in counts.most_common():
            print(f"{n:5}  {col}")


def patch_js(data, mapping, raw, hits):
    def swap(m):
        tok = m.group(0).decode().lower()
        new = mapping.get(tok)
        if new is None:
            return m.group(0)
        hits[tok] += 1
        return new.encode()
    data = HEX.sub(swap, data)
    for old, new in raw.items():
        hits[old] += data.count(old.encode())
        data = data.replace(old.encode(), new.encode())
    return data


def patch(apk, mapfile, out):
    with open(mapfile, "rb") as f:
        cfg = tomllib.load(f)
    mapping = {k.lower(): v for k, v in cfg.get("map", {}).items()}
    raw = cfg.get("raw", {})
    for k, v in mapping.items():
        assert re.fullmatch(r"#[0-9a-f]{6}", k) and re.fullmatch(r"#[0-9A-Fa-f]{6}", v), (k, v)
    for k, v in raw.items():
        assert len(k) == len(v), f"raw entry must keep its length: {k!r}"

    hits, notes = Counter(), []
    with zipfile.ZipFile(apk) as zin, zipfile.ZipFile(out, "w") as zout:
        for info in zin.infolist():
            if info.filename.startswith("META-INF/") and info.filename.upper().endswith(
                (".SF", ".RSA", ".DSA", ".EC", "MANIFEST.MF")
            ):
                continue  # old signature goes; apksigner writes a new one
            data = zin.read(info.filename)
            if info.filename == BUNDLE:
                orig = data
                if data[:8] == HERMES_MAGIC:
                    data = patch_hermes(data, mapping, raw, hits, notes)
                    verify_hermes(orig, data, mapping, raw, notes)
                    if hashlib.sha1(orig[:-20]).digest() == orig[-20:]:
                        data = data[:-20] + hashlib.sha1(data[:-20]).digest()
                        notes.append("hermes sha1 footer recomputed")
                else:
                    data = patch_js(data, mapping, raw, hits)
                assert len(data) == len(orig), "length changed"
            zi = zipfile.ZipInfo(info.filename, info.date_time)
            zi.compress_type = info.compress_type  # keep resources.arsc / .so stored
            zi.external_attr = info.external_attr
            zout.writestr(zi, data)

    full = {**mapping, **raw}
    for col, n in sorted(hits.items(), key=lambda x: -x[1]):
        print(f"{n:5}  {col} -> {full[col]}")
    for n in notes:
        print("note:", n)
    missing = {k for k in full if not hits.get(k)}
    if missing:
        print("not found in bundle:", ", ".join(sorted(missing)))
    print(f"wrote {out} (unsigned)")


if __name__ == "__main__":
    cmd, *args = sys.argv[1:] or ["-h"]
    if cmd == "scan" and len(args) == 1:
        scan(*args)
    elif cmd == "patch" and len(args) == 3:
        patch(*args)
    else:
        print(__doc__)
        sys.exit(1)
