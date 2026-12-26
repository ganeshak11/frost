// Sound and brightness for the sliders: the live levels from Sys, held still while
// a slider is in your hand. Changes go straight to wpctl, pactl and KDE's brightness service.
import QtQuick
import "../../../../../frost/bus"

Item {
    id: lv
    property bool active: true

    property real vol: 0;   property bool volMuted: false
    property real mic: 0;   property bool micMuted: false
    property real light: 0
    readonly property bool hasLight: Sys.light !== null
    readonly property string output: Sys.audio.output
    readonly property string input: Sys.audio.input
    readonly property var sinks: Sys.audio.sinks
    readonly property var sources: Sys.audio.sources
    readonly property var apps: Sys.audio.apps

    // While a slider is held, and for a moment after a change from here, incoming levels must not
    // snap it back. Cleared on release and on cancel (the desktop takes the mouse on press-and-hold).
    property bool dragging: false
    property double lastSet: 0
    function take(force) {
        if (!force && (dragging || Date.now() - lastSet < 1200)) return
        const a = Sys.audio
        vol = Math.min(1, a.vol); volMuted = a.volMuted; mic = Math.min(1, a.mic); micMuted = a.micMuted
        if (Sys.light) light = Sys.light.value
    }
    Connections { target: Sys; function onAudioChanged() { lv.take() } function onLightChanged() { lv.take() } }
    Component.onCompleted: take(true)
    // after letting go, show what the system really has (in case it changed meanwhile)
    Timer { id: settle; interval: 1300; onTriggered: if (!lv.dragging) lv.take(true) }

    function run(c) { Sys.exec.connectSource(c) }
    function setLevel(kind, v) {
        v = Math.max(0, Math.min(1, v))
        lastSet = Date.now(); settle.restart()
        if (kind === "vol") { vol = v; run("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + v.toFixed(2)) }
        else if (kind === "mic") { mic = v; run("wpctl set-volume @DEFAULT_AUDIO_SOURCE@ " + v.toFixed(2)) }
        else if (Sys.light) { light = v; run("qdbus6 org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0 org.kde.ScreenBrightness.Display.SetBrightness " + Math.max(1, Math.round(v * Sys.light.max)) + " 1") }   // 1: no on-screen indicator
    }
    function toggleMute(kind) {
        lastSet = Date.now(); settle.restart()
        if (kind === "vol") { volMuted = !volMuted; run("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle") }
        else if (kind === "mic") { micMuted = !micMuted; run("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle") }
    }
    function setDefault(isOutput, name) { run((isOutput ? "pactl set-default-sink " : "pactl set-default-source ") + Sys.q(name)) }
    function setApp(index, v) { run("pactl set-sink-input-volume " + index + " " + Math.round(Math.max(0, Math.min(1, v)) * 100) + "%") }
    function toggleApp(index) { run("pactl set-sink-input-mute " + index + " toggle") }
}
