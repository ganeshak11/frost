// System Observatory: live CPU, memory, GPU and disk, plus a 60-second
// network graph. Data comes from KDE's ksystemstats service (the same one
// System Monitor uses), and only while the desktop can be seen. Beside the title: what is wrong,
// if anything (hot, memory or disk full, busy); under the meters: who uses the most.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.ksysguard.sensors as Sensors
import "../../../../../frost/bus"

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation

    // the most pressing thing, if there is one
    readonly property string trouble: {
        const l = Sys.load
        return l.temp >= 90 ? "Hot · " + l.temp + "°" : l.mem >= 92 ? "Memory " + l.mem + "%" : l.disk >= 93 ? "Disk " + l.disk + "% full" : l.busy >= 88 ? "Busy · " + l.busy + "%" : ""
    }
    readonly property bool open: !Desk.covered        // measured only while the desktop can be seen
    onOpenChanged: if (!open) { downHist = []; upHist = [] }
    // the busiest apps, asked for only while the card is open
    property var busiest: ({ cpu: [], mem: [] })
    function askTop() {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = () => { if (xhr.readyState === XMLHttpRequest.DONE && xhr.status === 200) { try {
            root.busiest = JSON.parse(xhr.responseText)
            if (!root.downHist.length) { const n = root.busiest.net || [], twice = (k) => [].concat(...n.map(x => [x[k], x[k]])).slice(-60); root.downHist = twice(0); root.upHist = twice(1); root.tick() }      // two seconds each
        } catch (e) {} } }
        xhr.open("GET", "http://127.0.0.1:47825/top"); xhr.send()
    }
    Timer { interval: 4000; repeat: true; triggeredOnStart: true; running: root.open; onTriggered: root.askTop() }

    readonly property int rate: 1500
    Sensors.Sensor { id: cpu; enabled: root.open;     sensorId: "cpu/all/usage";               updateRateLimit: root.rate }
    Sensors.Sensor { id: cpuTemp; enabled: root.open; sensorId: "cpu/all/averageTemperature";  updateRateLimit: root.rate }
    Sensors.Sensor { id: memUsed; enabled: root.open; sensorId: "memory/physical/used";        updateRateLimit: root.rate }
    Sensors.Sensor { id: memTot; enabled: root.open;  sensorId: "memory/physical/total";       updateRateLimit: 60000 }
    Sensors.Sensor { id: gpu; enabled: root.open;     sensorId: "gpu/all/usage";               updateRateLimit: root.rate }
    Sensors.Sensor { id: gpuTemp; enabled: root.open; sensorId: "gpu/gpu1/temperature";        updateRateLimit: root.rate }
    Sensors.Sensor { id: dRead; enabled: root.open;   sensorId: "disk/all/read";               updateRateLimit: root.rate }
    Sensors.Sensor { id: dWrite; enabled: root.open;  sensorId: "disk/all/write";              updateRateLimit: root.rate }
    Sensors.Sensor { id: dUsed; enabled: root.open;   sensorId: "disk/all/usedPercent";        updateRateLimit: 60000 }
    Sensors.Sensor { id: down; enabled: root.open;    sensorId: "network/all/download";        updateRateLimit: 1000 }
    Sensors.Sensor { id: up; enabled: root.open;      sensorId: "network/all/upload";          updateRateLimit: 1000 }
    Sensors.Sensor { id: totDown; enabled: root.open; sensorId: "network/all/totalDownload";   updateRateLimit: 5000 }
    Sensors.Sensor { id: totUp; enabled: root.open;   sensorId: "network/all/totalUpload";     updateRateLimit: 5000 }

    function bytes(v, perSec) {
        const u = ["B", "KiB", "MiB", "GiB", "TiB"]; let i = 0; v = Number(v) || 0
        while (v >= 1024 && i < u.length - 1) { v /= 1024; i++ }
        return (i === 0 ? v.toFixed(0) : v.toFixed(v < 10 ? 1 : 0)) + " " + u[i] + (perSec ? "/s" : "")
    }
    function compact(v) {   // 48K, 1.2M: short enough for the metric header
        const u = ["B", "K", "M", "G"]; let i = 0
        while (v >= 1024 && i < u.length - 1) { v /= 1024; i++ }
        return (i === 0 || v >= 10 ? v.toFixed(0) : v.toFixed(1)) + u[i]
    }
    function deg(v) { return (Number(v) || 0) > 0 ? Math.round(v) + "°C" : "" }
    function openMonitor(page) { Sys.run("plasma-systemmonitor --page-name '" + page + "'") }

    // 60 seconds of network history
    signal tick()
    // ---- the laptop's backup, from Frost Link's local summary; what failed, from the backup's own log
    property var b: null
    function askBackup() {
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = () => { if (xhr.readyState === XMLHttpRequest.DONE) { try { root.b = xhr.status === 200 ? JSON.parse(xhr.responseText).backup || null : null } catch (e) { root.b = null } } }
        xhr.open("GET", "http://127.0.0.1:47830/fortis"); xhr.send()
    }
    Timer { interval: root.begun || (root.b && root.b.running) ? 4000 : 60000; running: root.open; repeat: true; triggeredOnStart: true; onTriggered: root.askBackup() }
    property bool begun: false          // "Back up now" was pressed: until the summary says it runs
    Timer { interval: 40000; running: root.begun; onTriggered: root.begun = false }
    onBChanged: if (b && b.running) begun = false
    property bool backupShown: false
    readonly property bool flawed: {     // it can finish "with errors" and still count as a success for systemd
        const l = b && b.log ? b.log.filter(x => /^\W*status:/i.test(x)) : []
        return !!b && !b.running && l.length > 0 && /error|fail/i.test(l[l.length - 1])
    }
    readonly property bool failed: !!b && !b.running && !!b.result && b.result !== "success" && !flawed
    property var wrong: []               // "frost (Directory not found)"
    readonly property string why: "journalctl --user -u fortis-backup.service -n 6000 -o cat --no-pager 2>/dev/null | awk '/Backup Started/ { n = 0 } /^✖/ && !/ attempt [0-9]/ { sub(/^✖ */, \"\"); w[n++] = $0 } END { for (i = 0; i < n && i < 6; i++) print w[i] }'"
    readonly property string ran: b && !b.running && (failed || flawed) ? String(b.last_end || b.last_run) : ""
    onRanChanged: { if (ran) exec.connectSource(why); else wrong = [] }
    P5Support.DataSource { id: exec; engine: "executable"; onNewData: (src, data) => { disconnectSource(src); root.wrong = (data["stdout"] || "").split("\n").map(x => x.trim()).filter(x => x) } }
    function moment(secs) {              // "3:09 PM" today, "Mon" this week, "20 Dec" before
        if (!secs) return ""
        const t = new Date(secs * 1000), n = new Date(), days = Math.round((new Date(n.getFullYear(), n.getMonth(), n.getDate()) - new Date(t.getFullYear(), t.getMonth(), t.getDate())) / 86400000)
        return days === 0 ? Bus.time(t) : days === 1 ? "yesterday" : days > 1 && days < 7 ? Qt.formatDate(t, "ddd") : Qt.formatDate(t, "d MMM")
    }
    readonly property string backup: {
        if (!b) return ""
        if (b.running) return "Backing up…"
        if (begun) return "Starting…"
        if (flawed) return "Backup: " + (wrong.length ? wrong.length + (wrong.length === 1 ? " problem" : " problems") : "with errors")
        const m = moment(failed ? b.last_end || b.last_run : b.last_success || b.last_end)
        return (failed ? "Backup failed" : "Backed up") + (m ? " " + m : "")
    }
    // ---- how long the battery lasts, or until it is full
    readonly property string battery: {
        const b = Sys.battery
        if (!b) return ""
        const h = Math.floor((b.mins || 0) / 60), m = (b.mins || 0) % 60, t = (h ? h + " h " : "") + (m || !h ? m + " min" : "")
        return b.pct + "%" + (b.mins ? "  ·  " + t.trim() + (b.status === "Charging" ? " to full" : " left") : b.status === "Charging" ? "  ·  charging" : "")
    }

    property var downHist: []
    property var upHist: []
    Timer {
        interval: 1000; running: root.open && root.downHist.length > 0; repeat: true
        onTriggered: {
            root.downHist = root.downHist.concat([Number(down.value) || 0]).slice(-60)
            root.upHist = root.upHist.concat([Number(up.value) || 0]).slice(-60)
            root.tick()
        }
    }

    fullRepresentation: GlassCard {
        Layout.minimumWidth: 600; Layout.preferredWidth: 640
        Layout.minimumHeight: 192; Layout.preferredHeight: 208
        Style { id: st }

        ColumnLayout {
            anchors { fill: parent; margins: st.pad }
            spacing: 10

            RowLayout {
                Layout.fillWidth: true; spacing: 14
                Text { text: "SYSTEM OBSERVATORY"; color: st.muted; font.pixelSize: 11; font.letterSpacing: 2.5 }
                Text { text: root.trouble; visible: text !== ""; color: st.accent; font.pixelSize: 11 }
                Item { Layout.fillWidth: true }
                Text {
                    text: root.backup; visible: text !== ""; font.pixelSize: 11
                    color: root.failed || root.flawed ? st.accent : bm.containsMouse || root.backupShown ? st.text : st.muted
                    MouseArea { id: bm; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.backupShown = !root.backupShown }
                }
                Text { text: root.battery; visible: text !== ""; color: st.muted; font.pixelSize: 11 }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 4; columnSpacing: 14
                Metric {
                    Layout.fillWidth: true; Layout.preferredHeight: 50
                    iconName: "cpu"; label: "CPU"
                    value: Math.round(cpu.value || 0) + "%"; detail: root.deg(cpuTemp.value)
                    ratio: (cpu.value || 0) / 100
                    onClicked: root.openMonitor("Processes")
                }
                Metric {
                    Layout.fillWidth: true; Layout.preferredHeight: 50
                    iconName: "memory"; label: "RAM"
                    value: root.bytes(memUsed.value).replace(" GiB", "G"); detail: "/" + Math.round((memTot.value || 0) / 1073741824) + "G"
                    ratio: memTot.value > 0 ? memUsed.value / memTot.value : 0
                    onClicked: root.openMonitor("Processes")
                }
                Metric {
                    Layout.fillWidth: true; Layout.preferredHeight: 50
                    iconName: "video-display"; label: "GPU"
                    value: Math.round(gpu.value || 0) + "%"; detail: root.deg(gpuTemp.value)
                    ratio: (gpu.value || 0) / 100
                    onClicked: root.openMonitor("Overview")
                }
                Metric {
                    Layout.fillWidth: true; Layout.preferredHeight: 50
                    iconName: "drive-harddisk"; label: "DISK"
                    value: Math.round(dUsed.value || 0) + "%"
                    detail: root.compact((Number(dRead.value) || 0) + (Number(dWrite.value) || 0)) + "/s"
                    ratio: (dUsed.value || 0) / 100; warnAt: 0.9
                    onClicked: root.openMonitor("Overview")
                }
            }

            // who is using it: processor time on the left, memory on the right
            // (or, after a click on the backup: what went wrong with it, and a button to run it now)
            RowLayout {
                visible: root.backupShown && !!root.b
                Layout.fillWidth: true; Layout.preferredHeight: 16; spacing: 18
                Text {
                    Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText; color: st.text; font.pixelSize: 11
                    text: root.wrong.length ? root.wrong.join("   ·   ") : root.failed ? "It stopped before the end" : root.b && root.b.running ? "Running now" : "Everything is copied"
                    HoverHandler { id: bh }
                    QQC2.ToolTip.visible: bh.hovered && truncated; QQC2.ToolTip.text: root.wrong.join("\n")
                }
                Text {
                    visible: !root.begun && !(root.b && root.b.running)
                    text: "Back up now"; color: nm.containsMouse ? st.text : st.accent; font.pixelSize: 11
                    MouseArea { id: nm; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: { root.begun = true; Sys.run("systemctl --user start --no-block fortis-backup.service") } }
                }
            }
            RowLayout {
                visible: !(root.backupShown && root.b)
                Layout.fillWidth: true; Layout.preferredHeight: 16; spacing: 18
                component Who: Text { Layout.fillWidth: true; Layout.preferredWidth: 10; color: st.muted; font.pixelSize: 11; elide: Text.ElideRight; textFormat: Text.PlainText }
                Who { text: root.busiest.cpu.length ? "Busiest:  " + root.busiest.cpu.map(x => x.name.replace(/\s+/g, " ") + " " + Math.round(x.pct) + "%").join("   ") : root.busiest.mem.length ? "Nothing is busy" : "" }
                Who { text: root.busiest.mem.length ? "Memory:  " + root.busiest.mem.map(x => x.name.replace(/\s+/g, " ") + " " + root.bytes(x.bytes).replace(" GiB", "G").replace(" MiB", "M")).join("   ") : ""; horizontalAlignment: Text.AlignRight }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: st.faint }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Rectangle { width: 8; height: 8; radius: 4; color: st.accent }
                Text { text: "↓ " + root.bytes(down.value, true); color: st.text; font.family: st.mono; font.pixelSize: 12 }
                Rectangle { width: 8; height: 8; radius: 4; color: st.text; opacity: 0.7 }
                Text { text: "↑ " + root.bytes(up.value, true); color: st.text; font.family: st.mono; font.pixelSize: 12 }
                Item { Layout.fillWidth: true }
                Text { text: "Σ " + root.bytes(totDown.value) + " / " + root.bytes(totUp.value); color: st.muted; font.family: st.mono; font.pixelSize: 10 }
            }

            Canvas {
                id: graph
                Connections { target: root; function onTick() { graph.requestPaint() } }
                Layout.fillWidth: true
                Layout.fillHeight: true
                onPaint: {
                    const ctx = getContext("2d"); ctx.reset()
                    const all = root.downHist.concat(root.upHist)
                    const max = Math.max(1024, ...all) * 1.15
                    const step = width / 59
                    function line(h, color, fill) {
                        if (h.length < 2) return
                        const off = 60 - h.length
                        ctx.beginPath()
                        for (let i = 0; i < h.length; i++) {
                            const x = (off + i) * step, y = height - h[i] / max * height
                            i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y)
                        }
                        ctx.strokeStyle = color; ctx.lineWidth = 1.5; ctx.stroke()
                        if (fill) {
                            ctx.lineTo((off + h.length - 1) * step, height); ctx.lineTo(off * step, height); ctx.closePath()
                            ctx.fillStyle = fill; ctx.fill()
                        }
                    }
                    line(root.upHist, "rgba(242,242,245,0.55)", null)
                    line(root.downHist, "#F21D43", "rgba(242,29,67,0.15)")
                }
            }
        }
    }
}
