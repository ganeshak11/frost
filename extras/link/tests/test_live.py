#!/usr/bin/env python3
"""Music both ways, against pretend players on a private bus: dbus-run-session -- extras/link/tests/test_live.py"""
import json, os, shutil, subprocess, sys, tempfile, threading, time, urllib.error, urllib.request
from pathlib import Path
import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib
V = GLib.Variant
HERE = Path(__file__).resolve().parent
T = Path(tempfile.mkdtemp()); PORT = 47931; B = f"http://127.0.0.1:{PORT}"
PNG = T / "cover.png"; PNG.write_bytes(b"\x89PNG\r\n\x1a\n" + b"x" * 500)
calls = []


class Player:
    """An MPRIS player on its own connection."""
    X = """<node><interface name="org.mpris.MediaPlayer2"><property name="Identity" type="s" access="read"/><method name="Raise"/></interface>
    <interface name="org.mpris.MediaPlayer2.Player"><method name="Next"/><method name="Previous"/><method name="PlayPause"/><method name="Play"/><method name="Pause"/><method name="Stop"/>
    <method name="Seek"><arg type="x" direction="in"/></method><method name="SetPosition"><arg type="o" direction="in"/><arg type="x" direction="in"/></method>
    <property name="PlaybackStatus" type="s" access="read"/><property name="Metadata" type="a{sv}" access="read"/><property name="Position" type="x" access="read"/>
    <property name="CanControl" type="b" access="read"/><property name="CanPlay" type="b" access="read"/><property name="CanPause" type="b" access="read"/><property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/><property name="CanSeek" type="b" access="read"/></interface></node>"""
    def __init__(s, name):
        s.name, s.status, s.at, s.t0, s.md = name, "Stopped", 0, time.time(), {}
        s.c = Gio.DBusConnection.new_for_address_sync(os.environ["DBUS_SESSION_BUS_ADDRESS"], Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        for i in Gio.DBusNodeInfo.new_for_xml(s.X).interfaces: s.c.register_object("/org/mpris/MediaPlayer2", i, s.call, s.get, None)
        Gio.bus_own_name_on_connection(s.c, "org.mpris.MediaPlayer2." + name, 0, None, None)
    def pos(s): return int(s.at + (time.time() - s.t0) * 1e6 * (s.status == "Playing"))
    def get(s, c, a, p, i, n): return {"Identity": V("s", s.name), "PlaybackStatus": V("s", s.status), "Metadata": V("a{sv}", s.md), "Position": V("x", s.pos())}.get(n) or V("b", True)
    def call(s, c, a, p, i, n, args, inv):
        calls.append((s.name, n) + tuple(args.unpack()))
        if n == "PlayPause": s.set("Paused" if s.status == "Playing" else "Playing")
        if n == "SetPosition": s.at, s.t0 = args.unpack()[1], time.time()
        if n == "Seek": s.at, s.t0 = s.pos() + args.unpack()[0], time.time()
        inv.return_value(None)
    def set(s, status=None, title=None, artist="Someone", length=200, art=None):
        s.at, s.t0 = s.pos(), time.time()
        if title is not None:
            s.at = 0; s.md = {"mpris:trackid": V("o", "/t/1"), "xesam:title": V("s", title), "xesam:artist": V("as", [artist]), "mpris:length": V("x", length * 1_000_000)}
            if art: s.md["mpris:artUrl"] = V("s", art)
        if status: s.status = status
        s.c.emit_signal(None, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                        V("(sa{sv}as)", ("org.mpris.MediaPlayer2.Player", {"PlaybackStatus": V("s", s.status), "Metadata": V("a{sv}", s.md)}, [])))


def ask(path, data=None, headers={}, t=30):
    try:
        with urllib.request.urlopen(urllib.request.Request(B + path, data=data, headers=headers), timeout=t) as r: b = r.read(); code = r.status
    except urllib.error.HTTPError as e: b, code = e.read(), e.code
    try: return code, json.loads(b)
    except ValueError: return code, b


bad = 0
def ok(what, cond, *more):
    global bad
    bad += not cond; print("ok  " if cond else "BAD ", what, *(more if not cond else ()), flush=True)


def tests():
    since = 0
    def live(wait=6):
        nonlocal since
        t = time.time(); j = ask(f"/live?since={since}&wait={wait}")[1]; since = j["v"]; return j, time.time() - t
    j, dt = live(); ok("nothing plays: answered at once", j["media"] is None and dt < 1, j, dt)
    j, dt = live(2); ok("nothing new: held until the wait is over", 1.8 < dt < 3, dt)
    def later(s, f, *a, **k): threading.Timer(s, lambda: GLib.idle_add(lambda: f(*a, **k) and False)).start()
    later(1.5, one.set, "Playing", "First song", art="file://" + str(PNG)); j, dt = live(); m = j["media"] or {}
    if not m.get("art"): j, _ = live(3); m = j["media"] or {}
    ok("a song starts: told within a second", dt < 2.7 and m.get("title") == "First song" and m["playing"], j, dt)
    c, b = ask("/laptop/art/" + m.get("art", "x")); ok("its picture", c == 200 and b == PNG.read_bytes(), c)
    ok("another picture's name gives nothing", ask("/laptop/art/abc")[0] == 404)
    later(1, one.set, "Playing", "Second song", art="file:///etc/passwd"); j, dt = live(); j2 = live(1)[0] if j["media"]["title"] != "Second song" else j
    ok("the next song", j2["media"]["title"] == "Second song", j2); c, b = ask("/laptop/art/" + (j2["media"]["art"] or "x")); ok("a file that is no picture isn't given away", c == 404, c, b)
    later(.5, two.set, "Playing", "Elsewhere"); live(2); ok("two at once: the first one stays", _title() == "Second song", _title())
    later(.5, one.set, "Paused"); j, dt = live(4); ok("the first pauses: the other one is shown", j["media"]["title"] == "Elsewhere", j)
    ask("/laptop/media/next", b""); time.sleep(.4); ok("next goes to the one that is shown", ("two", "Next") in calls and ("one", "Next") not in calls, calls)
    ask("/laptop/media/seek", b"120000"); j, dt = live(5); ok("a jump in the song is told", abs(j["media"]["position"] - 120000) < 3000, j)
    later(.2, two.set, "Paused"); live(3); ok("paused is told", not live(0)[0]["media"]["playing"])
    later(.3, mirror.set, "Playing", "From the phone itself"); live(2); ok("the phone's own music isn't sent back to it", _title() != "From the phone itself", _title())
    # the laptop's card presses for the phone
    threading.Timer(1, lambda: ok("a press reaches the phone that listens", ask("/phone/do/play-pause", b"")[0] == 200)).start(); j, dt = live(6)
    ok("... within a moment", j["do"] == [{"action": "play-pause", "ms": 0}] and dt < 1.5, j, dt)
    ask("/phone/do/seek", b"42000"); ok("seek carries the place", live(3)[0]["do"] == [{"action": "seek", "ms": 42000}])
    time.sleep(3.3); c, j = ask("/phone/do/next", b""); ok("nobody listens: says so", c == 503 and "isn't listening" in j["error"], c, j)
    ok("only known buttons", ask("/phone/do/format", b"")[0] == 404)
    # the phone's status and picture
    st = {"device": "P", "media": {"title": "Song", "playing": True, "position": 5000, "duration": 9000, "at": 1, "art": "a1"}}
    c, j = ask("/phone/status", json.dumps(st).encode()); ok("the phone's song; its picture is asked for", j == {"ok": True, "needArt": True}, j)
    jpg = b"\xff\xd8" + b"j" * 100; ask("/phone/art/a1", jpg); f = json.loads((T / "frost/link/phone.json").read_text())["media"]
    ok("... and kept", Path(f["artFile"]).read_bytes() == jpg and abs(f["at"] / 1000 - time.time()) < 5, f); ok("... and not asked for again", ask("/phone/status", json.dumps(st).encode())[1]["needArt"] is False)
    ok("only a JPEG", ask("/phone/art/a2", b"<html>")[0] == 400); ask("/phone/art/a3", jpg); ok("one picture is kept", [x.name for x in (T / "frost/link").glob("phone-art-*")] == ["phone-art-a3.jpg"])
    for h in ({"Origin": "https://evil.example"}, {"Sec-Fetch-Site": "cross-site"}): ok("a web page is turned away", ask("/phone/do/next", b"", h)[0] == 403 and ask("/notes", None, h)[0] == 403)
    ok("older phones still get what they read", {"battery", "media", "host"} <= set(ask("/laptop")[1]))
def _title(): return (ask("/live?since=0&wait=0")[1]["media"] or {}).get("title")


one, two, mirror = Player("one"), Player("two"), Player("kdeconnect.mpris_1")
srv = subprocess.Popen([sys.executable, HERE.parent / "frost-link", "daemon"], env={**os.environ, "FROST_LINK_PORT": str(PORT), "XDG_DATA_HOME": str(T)})
loop = GLib.MainLoop()
def run():
    for _ in range(50):
        try: ask("/hello"); break
        except OSError: time.sleep(.1)
    try: tests()
    except Exception as e: ok("ran to the end", False, repr(e), sys.exc_info()[2].tb_next.tb_lineno)
    loop.quit()
threading.Thread(target=run, daemon=True).start(); loop.run(); srv.kill(); shutil.rmtree(T)
print("all fine" if not bad else f"{bad} wrong"); sys.exit(bool(bad))
