#!/usr/bin/env python3
"""Frost's cards and the Control Centre (see frosthand.py and Ivory's press.py)."""
import frosthand
from frosthand import *
import press

LINK = HOME + "/.local/share/frost/link/"
def song(**k):
    m = {"title": "Fly Away", "artist": "The Phones", "player": "Spotify", "playing": True, "position": 30000, "duration": 200000, "at": int(time.time() * 1000), "artFile": "/nest/art1.png", "canPrev": True, "canNext": True, "canSeek": True, **k}
    json.dump({"device": "P", "received": int(time.time()), "until": int(time.time()) + 60, "battery": None, "media": m}, open(LINK + "p.tmp", "w")); os.replace(LINK + "p.tmp", LINK + "phone.json")
def media(): return (state().get("link") or {}).get("media") or {}
def visible(name): H.shot(name, "32,712,560,272"); from PIL import Image; return len(Image.open(f"/nest/shots/{name}.png").convert("L").crop((20, 60, 200, 240)).getcolors(300))
MUSIC = "32,712,560,272"; QC = "1632,280,256,288"; CAL = "1248,280,368,288"


# ---- clock, weather, focus
@test
def clock_24h():
    """a click switches between 12 and 24 hours, for the calendar and the island, too"""
    on = lambda: cfg("chronos", "use24h") == "true"; a = on(); H.click(97, 168); until(lambda: on() != a, "use24h to change"); wait(.6); H.shot("24h"); H.click(97, 168); until(lambda: on() == a, "and back")


@test
def clock_profiles():
    """Focus hides the other cards, Default brings them back"""
    H.click(126, 234); until(lambda: cfg("weather", "hidden") == "true", "the weather hidden"); ok(cfg("focus", "hidden") != "true", "the focus card stays"); wait(.6); H.shot("profile"); H.click(74, 234); until(lambda: cfg("weather", "hidden") != "true", "and back"); wait(.6)


@test
def weather_flip():
    H.click(170, 470); wait(.5); H.shot("weather-hours", "32,280,272,240"); H.click(170, 470); wait(.4); H.shot("weather-days", "32,280,272,240")


@test
def weather_offline_and_restart():
    """no connection: the last weather stays, even after Plasma starts again; back online it asks at once"""
    until(lambda: '"temperature_2m":' in cfg("weather", "last"), "the answer kept"); l = json.loads(cfg("weather", "last")); l["at"] -= 600000; setcfg("weather", last=json.dumps(l)); web(down=True); sh("bash /nest/frost/tests/reload.sh 6", 60); H.move(1176, 1005); wait(.5); H.shot("weather-kept", "32,280,272,240")
    n = open("/nest/web.log").read().count("open-meteo"); web(temp=31, code=61); H.click(1676, 340); until(lambda: not state()["net"]["online"], "Wi-Fi off"); wait(.5); H.click(1676, 340); until(lambda: state()["net"]["online"], "Wi-Fi on", 9)
    until(lambda: '"temperature_2m":31' in cfg("weather", "last"), "the new weather soon after", 35); H.shot("weather-new", "32,280,272,240"); web()


@test
def focus_timer():
    """length, start, pause, resume, stop"""
    setcfg("focus", phase="idle", focusMinutes=25, project="", stats="{}"); wait(.4)
    H.click(527, 354); until(lambda: cfg("focus", "focusMinutes") == "30", "30 minutes"); H.click(383, 354); until(lambda: cfg("focus", "focusMinutes") in ("25", ""), "25 minutes")
    H.click(456, 462); until(lambda: cfg("focus", "phase") == "focus", "it runs"); wait(1.2); H.shot("focus-on", "320,280,272,240")
    H.click(418, 462); until(lambda: cfg("focus", "phase") == "paused-focus", "paused"); wait(.4); H.click(418, 462); until(lambda: cfg("focus", "phase") == "focus", "resumed"); wait(.4)
    H.click(496, 462); until(lambda: cfg("focus", "phase") in ("idle", ""), "stopped")


# ---- the laptop, the phone, Tailscale
@test
def phone_buttons():
    """clipboard, ring; files with spaces in their names, two at once; the address copied"""
    d = HOME + "/Documents/"; [open(d + n, "w").write("x") for n in ("my file.txt", "it's (two) #2.txt")]; H.shot("phone", "32,536,560,160")
    with Log() as l: H.click(371, 651); l.has("phone-ring"); wait(1); H.click(334, 651); l.has("phone-clipboard"); wait(1)
    with Log() as l:
        H.click(299, 651); until(lambda: any("Send files" in c for c in windows()), "the file dialog", 9); wait(1.2); H.type(f'"{d}my file.txt" "{d}it\'s (two) #2.txt"'); wait(.5); H.shot("phone-files"); H.key("Enter")
        l.has("phone-share .*my%20file.txt|phone-share .*my file.txt"); l.has("phone-share .*two"); wait(.4); H.shot("phone-sent", "32,536,560,160"); print("     ", l.new()[-2:])
    H.click(90, 660); wait(.6); ok(sh("timeout 3 wl-paste -n") == "192.168.1.20", "the address copied")


@test
def tailscale_switch():
    with Log() as l:
        H.click(420, 582); l.has("^tailscale down"); until(lambda: state()["tailscale"]["state"] == "off", "off", 25); wait(.4); H.shot("ts-off", "32,536,560,160"); H.click(420, 582); l.has("^tailscale up"); until(lambda: state()["tailscale"]["state"] == "on", "on", 25)


# ---- the observatory, screen time, Observe
@test
def observatory():
    """each meter opens System Monitor, again and again; the backup's problems by name, and Back up now"""
    for i in range(4):
        with Log() as l: H.click(1310 + i * 155, 128); l.has("plasma-systemmonitor")
    H.move(1176, 1005); wait(1); H.shot("obs", "1248,56,640,208"); H.click(1725, 82); wait(.7); H.shot("obs-backup", "1248,56,640,208")
    with Log() as l: H.click(1835, 168); l.has("systemctl --user start --no-block fortis-backup.service"); wait(.5)
    H.shot("obs-started", "1248,56,640,208"); H.click(1735, 82); wait(.3)


@test
def screentime():
    with Log() as l: H.click(1700, 660); l.has("screentime summary"); H.shot("screentime", "1248,584,640,400")


@test
def observe():
    """token wrong, right, the site down; a click opens the dashboard"""
    js("const d = desktops()[0]; if (!d.widgets().some(w => w.type === 'org.frost.observe')) d.addWidget('org.frost.observe', 640, 560, 400, 240)"); wait(2.5)
    g = [int(float(x)) for x in js("for (const w of desktops()[0].widgets()) if (w.type === 'org.frost.observe') print([w.geometry.x, w.geometry.y + 48, w.geometry.width, w.geometry.height].join(','))").split(",")]; R = ",".join(map(str, g))
    setcfg("observe", url="https://observe.test", token="bad"); wait(1.8); H.shot("observe-bad", R); setcfg("observe", token="good"); wait(2); H.shot("observe-ok", R)
    with Log() as l: H.click(g[0] + g[2] // 2, g[1] + 24); l.has("browser https://observe.test")
    js("for (const w of desktops()[0].widgets()) if (w.type === 'org.frost.observe') w.remove()"); wait(.5)


# ---- the calendar
def events(): return json.loads(cfg("agenda", "events") or "[]")


@test
def agenda_words_and_undo():
    """plain words with a preview; right-click deletes, Undo brings it back; nothing is added without a name"""
    setcfg("agenda", events="[]"); wait(.5); H.click(1590, 483); wait(.6); H.type("tomorrow 5am"); wait(.4); H.key("Enter"); wait(.4); ok(not events(), "no event without a name"); H.type(" Tea with Sam weekly"); wait(.4); H.shot("agenda-words", CAL); H.key("Enter")
    e = until(events, "the event")[0]; ok(e["title"] == "Tea with Sam" and e["time"] == "05:00" and e["repeat"] == "weekly", str(e)); H.key("Esc"); wait(.6); H.shot("agenda-day", CAL)
    H.click(1450, 507, "right")
    until(lambda: not events(), "deleted"); wait(.4); H.shot("agenda-undo", CAL); H.click(1573, 540); until(lambda: len(events()) == 1, "back again"); wait(.3)


@test
def agenda_scrolls():
    """a long list: the wheel goes on; a click on one goes to its day"""
    H.click(1562, 307); wait(.4); setcfg("agenda", events=json.dumps([{"id": str(i), "date": time.strftime("%Y-%m-%d", time.localtime(time.time() + 86400 * i)), "time": "08:00", "title": f"Thing {i}", "repeat": "", "kind": ""} for i in range(1, 13)])); wait(.8)
    H.shot("agenda-long", CAL); H.scroll(1450, 515, -6); wait(.8); H.shot("agenda-long2", CAL)
    from PIL import Image, ImageChops; ok(ImageChops.difference(*[Image.open(f"/nest/shots/{n}.png").convert("L").crop((20, 220, 340, 270)) for n in ("agenda-long", "agenda-long2")]).getbbox(), "the list moved")
    H.click(1450, 507); wait(.6); H.shot("agenda-went", CAL); H.click(1562, 307); setcfg("agenda", events="[]")


# ---- music, here and on the phone
@test
def music_here():
    """nothing: no card. Play, pause, next, previous, seek, shuffle, repeat"""
    do("stop", "alpha"); do("stop", "beta"); wait(1); do("play", "alpha"); wait(2); H.shot("music", MUSIC); cx = 408
    with Log() as l:
        H.click(cx, 943); l.has("alpha pause"); wait(.4); H.click(cx, 943); l.has("alpha play"); wait(.4); H.click(cx + 55, 943); l.has("alpha next"); wait(.4); H.click(cx - 55, 943); l.has("alpha previous"); wait(.4); H.click(400, 903); l.has("alpha seek")
        H.click(cx + 103, 943); l.has("alpha loop"); H.click(cx - 103, 943); l.has("alpha shuffle"); H.shot("music2", MUSIC)
    do("stop", "alpha"); wait(1.2)


@test
def music_from_the_phone():
    """what the phone plays shows with a label, its buttons go to the phone; with music on both, the label changes between them"""
    do("stop", "alpha"); do("stop", "beta"); wait(.6); song(); until(lambda: media().get("title") == "Fly Away", "the song, at once", 2); wait(1.2); H.shot("music-phone", MUSIC); cx = 408
    with Log() as l:
        H.click(cx, 943); l.has("phone-do play-pause"); wait(.4); H.shot("music-phone-paused", MUSIC); song(); wait(.6); H.click(cx + 55, 943); l.has("phone-do next"); H.click(cx - 55, 943); l.has("phone-do previous"); H.click(400, 903); l.has("phone-do seek")
    song(title="A Rather Long Title That Does Not Fit In The Card At All, Not Even Nearly"); wait(.8); H.shot("music-phone-long", MUSIC)
    open("/nest/phone-gone", "w").close(); H.click(cx, 943); wait(.7); H.shot("music-phone-gone", MUSIC); os.remove("/nest/phone-gone"); wait(4)
    song(); do("play", "alpha"); wait(1.5); H.shot("music-both", MUSIC)
    with Log() as l: H.click(cx, 943); l.has("alpha pause"); wait(1); H.shot("music-both2", MUSIC); H.click(cx, 943); l.has("phone-do play-pause")
    do("stop", "alpha"); os.remove(LINK + "phone.json"); wait(.8)


# ---- Quick Controls
@test
def qc_switches():
    """Wi-Fi, Bluetooth, aeroplane; Silent, Night Light without a schedule, the microphone"""
    with Log() as l:
        H.click(1676, 340); l.has("nm-wireless False"); wait(.6); H.click(1676, 340); l.has("nm-wireless True"); until(lambda: state()["net"]["online"], "online", 9); H.click(1729, 340); l.has("rfkill blocked"); wait(.8); H.click(1729, 340); l.has("rfkill free"); wait(.8)
        n = state()["night"]; H.click(1789, 452); until(lambda: state()["night"] != n, "Night Light to change"); wait(.5); H.shot("qc-night", QC); H.click(1789, 452); until(lambda: not state()["night"]["running"], "and off again"); wait(.5)
    m = sh("wpctl get-volume @DEFAULT_AUDIO_SOURCE@"); H.click(1847, 452); until(lambda: sh("wpctl get-volume @DEFAULT_AUDIO_SOURCE@") != m, "the microphone"); H.click(1847, 452); until(lambda: sh("wpctl get-volume @DEFAULT_AUDIO_SOURCE@") == m, "and back")


@test
def qc_faders():
    v = lambda: float(sh("wpctl get-volume @DEFAULT_AUDIO_SINK@").split()[1]); H.drag(1847, 340, 1847, 390); wait(.6); a = v(); H.scroll(1847, 370, 2); wait(.6); ok(v() > a, f"louder: {a} {v()}"); b = state()["light"]["value"]; H.scroll(1789, 370, -2); until(lambda: state()["light"]["value"] < b, "darker")


@test
def qc_opens_again():
    """settings and screenshot work again while that app is still open; the power button asks"""
    with Log() as l: H.click(1789, 511); wait(.5); H.click(1789, 511); l.has("^systemsettings", 2); H.click(1731, 511); wait(.5); H.click(1731, 511); l.has("^spectacle -r", 2)


@test
def qc_open_wifi():
    """an open network is joined without a password; one with a lock asks"""
    H.click(1676, 340, "right"); wait(1.2)
    with Log() as l: H.click(1720, 429); l.has("nm-add-activate Cafe Free password=$"); wait(2); H.click(1720, 389); wait(.8); H.shot("qc-password", "1620,270,290,310"); H.type("secret12"); H.key("Enter"); l.has("nm-add-activate Office Net password=secret12"); wait(1.5)
    H.click(1658, 307); wait(.5); H.click(1676, 340); wait(1); H.click(1676, 340); until(lambda: state()["net"]["name"] == "Home", "home again", 9)


@test
def control_centre():
    """Meta+Alt+C, right-click on the island: open; Do Not Disturb, Night Light, settings; Esc"""
    H.key("Meta+Alt+C"); until(lambda: popup(300, 300), "open"); wait(.7); H.shot("cc", "740,30,440,450"); n = state()["night"]; H.click(1130, 170); until(lambda: state()["night"] != n, "Night Light"); wait(.4); H.shot("cc2", "740,30,440,450"); H.click(1130, 170); wait(.6)
    H.click(840, 85); wait(1); H.shot("cc-wifi", "740,30,440,450"); H.key("Esc"); wait(.3); H.key("Esc"); until(lambda: not popup(300, 300), "closed"); wait(.4)
    H.click(950, 20, "right"); until(lambda: popup(300, 300), "open again")
    with Log() as l: H.click(1093, 433); l.has("^systemsettings")


# ---- what it costs, and errors
def ticks(rx): return {p: sum(map(int, open(f"/proc/{p}/stat").read().rsplit(")", 1)[1].split()[11:13])) for p in sh(f"pgrep -f '{rx}'").split() if os.path.exists(f"/proc/{p}/stat")}


@test
def quiet_when_covered():
    """a full-screen window over the cards: they stop measuring; what each program costs, idle and covered"""
    names = {"plasmashell": "^plasmashell", "ksystemstats": "ksystemstats", "helper": "frost/bin/frostd"}
    def cost(t=8): a = {k: ticks(v) for k, v in names.items()}; wait(t); return {k: round(sum(n - a[k].get(p, n) for p, n in ticks(v).items()) / t, 1) for k, v in names.items()}
    H.move(1176, 1005); wait(1); idle = cost(); w = subprocess.Popen(["app-two"]); wait(2); H.key("Meta+PgUp") if False else sh("""echo 'for (const w of workspace.windowList()) if (w.resourceClass == "app-two") w.setMaximize(true, true)' > /tmp/m.js; i=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadScript /tmp/m.js m$RANDOM); qdbus6 org.kde.KWin /Scripting/Script$i org.kde.kwin.Script.run""")
    wait(2.5); H.shot("covered"); full = cost(); w.kill(); sh("pkill -f app-two"); print("      % of a core, idle:", idle, " covered:", full); ok(full["ksystemstats"] < 1.5, "no measuring while covered: %s" % full)


@test
def no_errors():
    bad = sorted({l.strip()[:200] for l in open("/nest/log/shell.log", errors="replace") if re.search("org.frost|frost/bus", l) and re.search("Error|not a function|Cannot|Unable|loop", l)}); ok(not bad, "\n".join(bad[:8]))


if __name__ == "__main__": press.main()
