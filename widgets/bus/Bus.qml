// What Frost's widgets tell each other. All of Plasma's widgets run in one QML
// engine, so they all see this same object. Installed in ~/.local/share/frost/bus.
pragma Singleton
import QtQuick

QtObject {
    // the focus timer (org.frost.focus): {phase, endsAt, pausedLeft, total, project}; and what others may ask of it
    property var focus: null
    signal focusDo(string what)                          // toggle, reset, start

    // the calendar (org.frost.agenda): the next event {title, date, time, at}, and adding one in plain words
    property var next: null
    property var parseEvent: null                        // text -> {date, time, title, repeat, kind} or null; the calendar's own reading of it
    signal addEvent(string text)

    // the weather (org.frost.weather): {city, temp, words, icon}
    property var weather: null
    property bool h24: false                             // the clock's choice, for every other time on the screen

    // the island (org.frost.island)
    signal banner(var b)                                 // {icon, title, value, body, tint, urgent}
    signal timer(int seconds, string label)
    signal openSheet(); signal openControlCentre(); signal openIsland()

    function time(d) { return Qt.formatTime(d, h24 ? "HH:mm" : "h:mm AP") }
    function hhmm(t) {                                   // "17:00" -> the same, or "5:00 PM"
        if (!t) return ""
        const [h, m] = t.split(":").map(Number)
        return h24 ? t : (h % 12 || 12) + ":" + String(m).padStart(2, "0") + (h < 12 ? " AM" : " PM")
    }
}
