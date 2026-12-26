// The state of the system, live, from Frost's one helper (../bin/frostd): it answers
// the moment something changes. Started here when it isn't running.
pragma Singleton
import QtQuick
import org.kde.plasma.plasma5support as P5Support

QtObject {
    id: s
    property bool ok: false
    property var audio: ({ vol: 0, volMuted: false, output: "", mic: 0, micMuted: false, input: "", sinks: [], sources: [], apps: [] })
    property var light: null            // {value 0..1, max}
    property var night: ({ available: false, enabled: false, running: false, inhibited: false })
    property var battery: null          // {pct, status, ac, mins}
    property var power: null            // {profile, profiles}
    property var privacy: ({ mic: [], cam: [], rec: [] })
    property var downloads: ({ going: [], recent: [] })
    property var shot: null             // {path, at}
    property var net: ({ online: true, connected: true, login: false, name: "", kind: "", ip: "" })
    property var tailscale: ({ state: "…", self: "", peers: [] })
    property var phone: []
    property var link: null
    property int wake: 0
    property var load: ({ cpu: 0, busy: 0, temp: 0, mem: 0, disk: 0 })
    signal online()                     // the internet came back, or the laptop woke up: a good moment to fetch things again

    readonly property var names: ["audio", "light", "night", "battery", "power", "privacy", "downloads", "shot", "net", "tailscale", "phone", "link", "wake", "load"]
    property int ver: -1
    property double started: 0
    property double asked: 0
    property var req: null
    function poll() {
        const xhr = new XMLHttpRequest()
        req = xhr; asked = Date.now()
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || xhr !== s.req) return
            s.req = null
            let d = null
            if (xhr.status === 200) { try { d = JSON.parse(xhr.responseText) } catch (e) {} }
            if (!d) {
                s.ok = false; s.ver = -1
                if (Date.now() - s.started > 5000) { s.started = Date.now(); s.exec.connectSource(s.helper) }
                s.retry.restart(); return
            }
            const was = s.net.online, woke = s.wake, first = !s.ok
            for (const k of s.names) if (d.state[k] !== undefined) s[k] = d.state[k]
            s.ver = d.ver; s.ok = true
            if (!first && s.net.online && (!was || s.wake !== woke)) s.online()
            Qt.callLater(s.poll)
        }
        xhr.open("GET", "http://127.0.0.1:47825/state?since=" + ver); xhr.send()
    }
    // a shell command, detached: a window it opens never keeps the same button from working again
    function run(c) { exec.connectSource("setsid sh -c " + q(c) + " >/dev/null 2>&1 &") }
    function q(x) { return "'" + String(x).replace(/'/g, "'\\''") + "'" }

    readonly property string helper: "setsid python3 " + q(Qt.resolvedUrl("../bin/frostd").toString().replace("file://", "")) + " >/dev/null 2>&1 &"
    property P5Support.DataSource exec: P5Support.DataSource { engine: "executable"; onNewData: (src) => disconnectSource(src) }
    property Timer retry: Timer { interval: 700; onTriggered: s.poll() }
    // an answer always comes within 25 s; if not (the laptop slept), ask again
    property Timer guard: Timer { interval: 10000; running: true; repeat: true; onTriggered: if (s.req && Date.now() - s.asked > 40000) { const o = s.req; s.req = null; o.abort(); s.ver = -1; s.poll() } }
    Component.onCompleted: poll()

    // ---- what the widgets change
    property double held: 0             // a level that was just set here isn't overwritten by an older answer
    function setVol(v) { exec.connectSource("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + v.toFixed(2)) }
    // Night Light: a schedule set in System Settings is paused and resumed; without one it is simply switched on or off
    readonly property bool nightOn: night.enabled && !night.inhibited
    // KWin hears only of values that change: when it and the file don't agree, writing the same value again does nothing.
    // So look a moment later whether it did what was wanted last, and if not, write the opposite first.
    property var nightWant: null
    readonly property string nightKey: "k() { kwriteconfig6 --notify --file kwinrc --group NightColor --key \"$@\"; }; "
    property Timer nightLook: Timer {
        interval: 900; property int tries: 0
        onTriggered: {
            if (s.nightWant === null || s.night.enabled === s.nightWant || ++tries > 3) { s.nightWant = null; return }
            s.run(s.nightKey + "k Active --type bool " + !s.nightWant + "; sleep 0.2; k Active --type bool " + s.nightWant); restart()
        }
    }
    function toggleNight() {
        if (nightWant === null && night.enabled && night.inhibited) { run('qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut "Toggle Night Color"'); return }
        const on = !(nightWant === null ? night.enabled : nightWant)
        nightWant = on; nightLook.tries = 0; nightLook.restart()
        run(nightKey + (on ? "[ -n \"$(kreadconfig6 --file kwinrc --group NightColor --key Mode)\" ] || k Mode Constant; " : "") + "k Active --type bool " + on)
    }
    function setProfile(p) { run("powerprofilesctl set " + p) }
    function settings(page) { run("systemsettings " + (page || "")) }
}
