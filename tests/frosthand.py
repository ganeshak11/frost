"""Ivory's press.py (see there), for Frost: its widgets, its helper's port, and where things are on its desktop."""
import json, sys
sys.path[:0] = ["/ivory/tests"]
import press

press.FIND = press.FIND.replace("org.ivory.", "org.frost.")
_sh = press.sh
press.sh = lambda c, t=20: _sh(c.replace("/ivory/tests/reload.sh", "/nest/frost/tests/reload.sh"), t)
press.state = lambda: json.loads(_sh("curl -s 'http://127.0.0.1:47825/state?since=-1'"))["state"]
def spotlight(): _sh("qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu")


def popup(w=0, h=0):
    """as in press.py, but the bars at the top and the bottom are always there"""
    for x in press.windows():
        c, _, _, _, g = (x.split("|") + [""] * 5)[:5]
        if c != "org.kde.plasmashell" or not g: continue
        g = tuple(map(int, g.split(",")))
        if (g[1] < 8 and abs(g[0] + g[2] / 2 - 960) < 30) or g[1] > 900 or g[2] > 1900: continue
        if g[2] >= w and g[3] >= h: return g
press.popup = popup


PLACES = {(1614, 857): (1695, 452),                                                                               # Silent
          (859, 113): (841, 99), (1002, 113): (972, 99), (1111, 113): (1117, 99),                                  # the island: 5m, 15m, Stopwatch
          (961, 109): (950, 110), (902, 109): (897, 110), (909, 109): (902, 110), (1024, 109): (1002, 110), (972, 109): (946, 110),      # +1 min, Pause, Resume, Cancel, Reset
          (1040, 118): (1062, 109), (1094, 118): (1106, 109)}                                                      # the focus timer: Pause, Stop
class Hand(type(press.H)):
    """Ivory's tests press some things by their place on Ivory's desktop: here they are elsewhere"""
    def click(s, x, y, *a, **k):
        if (x, y) == (1696, 150): return spotlight()           # (Ivory's search card)
        return super().click(*PLACES.get((x, y), (x, y)), *a, **k)
    def scroll(s, x, y, n): return super().scroll(*PLACES.get((x, y), (x, y)), n)
press.H.__class__ = Hand
from press import *
