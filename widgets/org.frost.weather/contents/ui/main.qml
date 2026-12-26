// Weather Intelligence: current conditions, feels-like, humidity, wind,
// today's high/low, a rain alert for the next 6 hours, and a forecast strip
// you can flip between the next hours and the next 5 days (click it).
// Data: Open-Meteo (free, no account). Only the configured city's
// coordinates are sent. Refreshes every 15 minutes, and when the connection comes back;
// the last answer is kept, so a restart without internet still shows it (with its time
// once it's an hour old). Rain within the hour is announced through the island.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import "../../../../../frost/bus"

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation

    property var wx: null
    property double at: 0                    // when that answer came
    property double clock: Date.now()
    property bool failed: false
    readonly property bool stale: at > 0 && clock - at > 3600000
    readonly property string status: !wx ? (failed ? "Offline" : "Loading…") : stale ? "from " + Bus.time(new Date(at)) : ""
    property bool showDaily: true

    function wmo(code, night) {   // WMO weather code -> [text, icon]
        const n = night ? "-night" : ""
        if (code === 0) return ["Clear", "weather-clear" + n]
        if (code <= 2) return ["Partly cloudy", "weather-few-clouds" + n]
        if (code === 3) return ["Overcast", "weather-overcast"]
        if (code <= 48) return ["Fog", "weather-fog"]
        if (code <= 57) return ["Drizzle", "weather-showers-scattered" + n]
        if (code <= 67) return ["Rain", "weather-showers"]
        if (code <= 77) return ["Snow", "weather-snow"]
        if (code <= 82) return ["Rain showers", "weather-showers-scattered" + n]
        if (code <= 86) return ["Snow showers", "weather-snow-scattered"]
        return ["Thunderstorm", "weather-storm"]
    }

    Component.onCompleted: { try { const l = JSON.parse(Plasmoid.configuration.last); if (l.place === place() && Date.now() - l.at < 86400000) { wx = l.wx; at = l.at } } catch (e) {} refresh() }
    function place() { const c = Plasmoid.configuration; return c.latitude + "," + c.longitude }
    property var req: null
    property string asked: ""
    function refresh() {
        if (req) { const o = req; req = null; o.abort() }
        const c = Plasmoid.configuration, xhr = new XMLHttpRequest(), where = place()
        req = xhr; asked = where
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE || xhr !== root.req) return
            root.req = null; root.clock = Date.now()
            try {
                if (xhr.status !== 200) throw 0
                const d = JSON.parse(xhr.responseText); if (!d.current) throw 0
                root.wx = d; root.at = root.clock; root.failed = false
                Plasmoid.configuration.last = JSON.stringify({ wx: d, at: root.at, place: where })
                timer.interval = 15 * 60000; root.rainSoon()
            } catch (e) { root.failed = true; timer.interval = root.at && root.clock - root.at < 3600000 ? 2 * 60000 : 30000 }
            timer.restart()
        }
        xhr.open("GET", "https://api.open-meteo.com/v1/forecast?latitude=" + c.latitude + "&longitude=" + c.longitude
            + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
            + "&hourly=temperature_2m,weather_code,precipitation_probability,is_day"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"
            + "&minutely_15=precipitation,precipitation_probability&past_minutely_15=1&forecast_minutely_15=6&timezone=auto&forecast_days=5")
        xhr.send(); stuck.restart()
    }
    Timer { id: timer; interval: 15 * 60000; running: true; repeat: true; onTriggered: root.refresh() }      // (never triggeredOnStart: refresh() restarts it)
    Timer { id: stuck; interval: 25000; onTriggered: if (root.req) { const o = root.req; root.req = null; o.abort(); root.failed = true; timer.interval = 30000; timer.restart() } }     // no answer: let go, try again
    Timer { interval: 60000; running: true; repeat: true; onTriggered: root.clock = Date.now() }
    // a new place in the settings: fetch it now, not at the next 15-minute tick
    // (Plasma says "latitude changed" after any setting is saved, also `last`, which refresh() saves: look whether it did)
    Timer { id: placeChanged; interval: 800; onTriggered: if (root.place() !== root.asked) { root.wx = null; root.at = 0; root.failed = false; root.refresh() } }
    Connections {
        target: Plasmoid.configuration
        function onLatitudeChanged() { placeChanged.restart() }
        function onLongitudeChanged() { placeChanged.restart() }
    }
    Connections { target: Sys; function onOnline() { if (Date.now() - root.at > 5 * 60000) root.refresh() } }     // back online, or awake again

    // ---- rain within the hour: once, through the island
    property double lastRain: 0
    function rainSoon() {
        if (!Plasmoid.configuration.rainAlerts || Date.now() - lastRain < 2 * 3600000 || !wx.minutely_15) return
        const m = wx.minutely_15, t = Date.now()
        let i0 = 0
        for (let i = 0; i < m.time.length; i++) if (new Date(m.time[i]).getTime() <= t) i0 = i
        if ((m.precipitation[i0] || 0) >= 0.1) return                 // already raining
        for (let k = i0 + 1; k < Math.min(m.time.length, i0 + 5); k++) {
            if ((m.precipitation[k] || 0) < 0.2 && (m.precipitation_probability[k] || 0) < 70) continue
            lastRain = t
            Bus.banner({ icon: "weather-showers", title: "Rain in about " + Math.max(5, Math.round((new Date(m.time[k]).getTime() - t) / 60000 / 5) * 5) + " min", value: Plasmoid.configuration.city, tint: "#60a5fa" })
            return
        }
    }
    // ---- the hours to come, and which of the days is today (a kept answer may be from yesterday)
    readonly property var hours: {
        if (!wx || !wx.hourly) return []
        const h = wx.hourly, out = []
        for (let i = 0; i < h.time.length && out.length < 12; i++) {
            const t = new Date(h.time[i]); if (t.getTime() <= root.clock) continue
            out.push({ t: t, temp: Math.round(h.temperature_2m[i]), rain: h.precipitation_probability[i] || 0, icon: wmo(h.weather_code[i], !h.is_day[i])[1] })
        }
        return out
    }
    readonly property int day0: wx ? Math.max(0, wx.daily.time.indexOf(Qt.formatDate(new Date(clock), "yyyy-MM-dd"))) : 0
    function hour(t) { return Bus.h24 ? Qt.formatTime(t, "HH:mm") : Qt.formatTime(t, "h AP") }
    Binding { target: Bus; property: "weather"; value: root.wx && !root.stale ? { city: Plasmoid.configuration.city, temp: Math.round(root.wx.current.temperature_2m), words: root.now[0], icon: root.now[1] } : null }

    readonly property var cur: wx ? wx.current : null
    readonly property var now: cur ? wmo(cur.weather_code, !cur.is_day) : ["", "weather-none-available"]
    readonly property string rainAlert: {
        const wet = stale ? null : hours.slice(0, 6).find(h => h.rain >= 60)
        return wet ? "Rain likely around " + hour(wet.t) + " (" + wet.rain + "%)" : ""
    }

    fullRepresentation: GlassCard {
        id: card
        Layout.minimumWidth: 256; Layout.preferredWidth: 272
        Layout.minimumHeight: 224; Layout.preferredHeight: 240
        Style { id: st }
        // narrow card: details go under the temperature instead of beside it
        readonly property bool compact: width < 380

        component K: Text { color: st.muted; font.pixelSize: 11 }
        component V: Text { color: st.text; font.family: st.mono; font.pixelSize: 11; Layout.alignment: Qt.AlignRight }
        component Details: GridLayout {
            columnSpacing: 10; rowSpacing: 1
            K { text: "Feels like" }  V { text: root.cur ? Math.round(root.cur.apparent_temperature) + "°" : "–" }
            K { text: "Hi / Lo" }     V { text: root.wx ? Math.round(root.wx.daily.temperature_2m_max[root.day0]) + "°/" + Math.round(root.wx.daily.temperature_2m_min[root.day0]) + "°" : "–" }
            K { text: "Humidity" }    V { text: root.cur ? root.cur.relative_humidity_2m + "%" : "–" }
            K { text: "Wind" }        V { text: root.cur ? Math.round(root.cur.wind_speed_10m) + " km/h" : "–" }
        }

        ColumnLayout {
            anchors { fill: parent; margins: st.pad }
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                Text { text: Plasmoid.configuration.city.toUpperCase(); color: st.muted; font.pixelSize: 11; font.letterSpacing: 2.5 }
                Item { Layout.fillWidth: true }
                Text { text: root.status; color: root.stale ? st.muted : st.accent; font.pixelSize: 11; visible: text.length > 0 }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Kirigami.Icon { source: root.now[1]; Layout.preferredWidth: 52; Layout.preferredHeight: 52 }
                ColumnLayout {
                    spacing: 0
                    Text { text: root.cur ? Math.round(root.cur.temperature_2m) + "°" : "–"; color: st.text; font.family: st.mono; font.pixelSize: 38 }
                    Text { text: root.now[0]; color: st.text; font.pixelSize: 14 }
                }
                Item { Layout.fillWidth: true }
                Details { visible: !card.compact; columns: 2 }
            }
            Details { visible: card.compact; columns: 4; Layout.fillWidth: true }

            Text {
                text: root.rainAlert
                visible: text.length > 0
                color: st.accent; font.pixelSize: 11
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: st.faint }

            // forecast strip: click to flip between 5 days and the next hours
            Row {
                id: strip
                Layout.fillWidth: true
                Layout.fillHeight: true
                Repeater {
                    model: !root.wx ? 0 : root.showDaily ? root.wx.daily.time.length - root.day0 : Math.floor(root.hours.length / 2)
                    ColumnLayout {
                        visible: index < 5
                        width: strip.width / 5
                        spacing: 1
                        readonly property var d: root.wx
                        readonly property int di: Math.min(index + root.day0, d.daily.time.length - 1)
                        readonly property var h: root.hours[index * 2] || { t: new Date(), temp: "–", icon: "" }      // every 2nd hour
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            color: st.muted; font.pixelSize: 10
                            text: root.showDaily ? (index === 0 ? "Today" : Qt.formatDate(new Date(d.daily.time[di] + "T00:00"), "ddd"))
                                                 : root.hour(h.t)
                        }
                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 22; Layout.preferredHeight: 22
                            source: root.showDaily ? root.wmo(d.daily.weather_code[di], false)[1]
                                                   : h.icon
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            color: st.text; font.family: st.mono; font.pixelSize: 10
                            text: root.showDaily ? Math.round(d.daily.temperature_2m_max[di]) + "°/" + Math.round(d.daily.temperature_2m_min[di]) + "°"
                                                 : h.temp + "°"
                        }
                    }
                }
            }
        }
        MouseArea {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: 60
            cursorShape: Qt.PointingHandCursor
            onClicked: root.showDaily = !root.showDaily
        }
    }
}
