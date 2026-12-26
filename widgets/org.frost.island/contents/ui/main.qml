// Dynamic Island for Plasma.
//
// A black pill at the top centre of the screen that shows live activities and
// morphs (with a springy animation) as things happen:
//   idle         the time; an orange dot when an app is using the microphone
//   music        artwork + live beat bars (any MPRIS player)
//   focus        timer icon + countdown from the Frost Focus widget
//   recording    red dot + elapsed time while the screen is recorded / shared
//   timer        countdown started here or from Spotlight (stopwatch counts up)
//   transfers    Dolphin / KIO copies and moves, Firefox / Brave downloads
//   two at once  the most important one in the pill, the next as a bubble
//   privacy      green dot = camera in use, orange dot = microphone in use
// Events briefly expand it into a banner, then it shrinks back:
//   notifications (with their own buttons, and a place to reply when the app offers one;
//   click to open, hover to keep it), charger plugged in (a wide pill whose battery fills up)
//   or out, low battery (with a button for the power saver), a screenshot (thumbnail: drag it
//   anywhere, click to open, Copy / Show in Folder), Bluetooth device connected, Do Not Disturb
//   on/off, timer finished, download finished, and what other cards announce (rain, reminders)
// Click the pill to expand it: full music player, big focus timer (pause, stop), or (when
// idle) date, weather, what's next, battery, devices, timers and your latest notifications.
// It collapses when the pointer leaves it; opened with its shortcut, it waits for the pointer first.
// Volume, brightness, mute and other on-screen displays slide out of the pill as a level bar
// (through the Frost OSD bridge, widgets/osd-bridge), and new banners make a soft sound unless
// Do Not Disturb is on. System state comes live from Frost's helper (Sys), never by polling.
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.mpris as Mpris
import org.kde.notificationmanager as NotificationManager
import org.kde.bluezqt as BluezQt
import "../../../../../frost/bus"

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation
    toolTipMainText: ""
    toolTipSubText: ""
    // the widget's global shortcut (right-click > Configure > Keyboard Shortcuts) opens/closes the island
    activationTogglesExpanded: false
    // Plasma both emits activated() and sets `expanded` when the shortcut fires;
    // either one toggles the island, the guard stops them cancelling out
    property double lastToggle: 0
    function toggleOpen() {
        if (!ready || Date.now() - lastToggle < 400) return      // (Plasma also "opens" it once at every start)
        lastToggle = Date.now()
        current ? nextBanner() : (visited = false, isOpen = !isOpen)
    }
    Connections { target: Plasmoid; function onActivated() { root.toggleOpen() } }
    // right-click or scroll down on the pill opens the Control Centre
    function openControlCentre() { Bus.openControlCentre(); return true }
    Connections {
        target: Bus
        function onBanner(b) { root.banner(b) }
        function onTimer(seconds, label) { root.startTimer(seconds, label) }
        function onOpenIsland() { root.toggleOpen() }
    }
    onExpandedChanged: (on) => { if (on) { root.toggleOpen(); Qt.callLater(() => root.expanded = false) } }

    readonly property color accent: "#F21D43"
    readonly property color text: "#F2F2F5"
    readonly property color muted: "#9A9AA6"
    readonly property string mono: "JetBrains Mono"
    readonly property int pillH: 32
    readonly property int pillTop: 4

    // ---- clock -------------------------------------------------------------
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; triggeredOnStart: true; onTriggered: { root.now = new Date(); root.tickMusic(); root.checkTimer() } }

    // ---- music -------------------------------------------------------------
    Mpris.Mpris2Model { id: mpris }
    readonly property var player: mpris.currentPlayer
    readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing
    property double lastPlaying: 0
    readonly property bool musicActive: !!player && (player.track || "").length > 0 && (playing || now.getTime() - lastPlaying < 30000)
    onPlayingChanged: lastPlaying = Date.now()
    function tickMusic() { if (playing) { lastPlaying = Date.now(); player.updatePosition() } }
    function clock(us) { const s = Math.max(0, Math.floor((us || 0) / 1e6)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }

    property var bars: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    property double lastStart: 0
    property bool barsBusy: false          // one request at a time
    readonly property string beatsHelper: "setsid python3 '" + Qt.resolvedUrl("../code/beats.py").toString().replace("file://", "") + "' >/dev/null 2>&1 &"
    Timer {
        interval: 60; repeat: true; running: root.playing && root.musicActive
        onTriggered: {
            if (root.barsBusy) return
            root.barsBusy = true
            const xhr = new XMLHttpRequest()
            xhr.onreadystatechange = () => {
                if (xhr.readyState !== XMLHttpRequest.DONE) return
                root.barsBusy = false
                if (xhr.status === 200) { try { const v = JSON.parse(xhr.responseText); if (v.length) root.bars = v.filter((_, i) => i % 2 === 0).slice(0, 16) } catch (e) {} }
                else if (Date.now() - root.lastStart > 5000) { root.lastStart = Date.now(); exec.connectSource(root.beatsHelper) }
            }
            xhr.open("GET", "http://127.0.0.1:47821/"); xhr.send()
        }
        onRunningChanged: if (!running) root.bars = root.bars.map(() => 0)
    }

    // ---- the system: battery, privacy, downloads, screenshots, bluetooth ------------
    readonly property var battery: Sys.battery
    property var wasBattery: null
    onBatteryChanged: {
        const b = battery, o = wasBattery; wasBattery = b
        if (!b || !o || !ready) return
        if (b.ac && !o.ac) banner({ kind: "charge", pct: b.pct })
        else if (!b.ac && o.ac) banner({ icon: "battery-full", title: "On battery", value: b.pct + "%" })
        if (!b.ac) for (const at of [20, 10, 5]) if (b.pct <= at && o.pct > at) {
            const p = Sys.power, can = p && p.profile !== "power-saver" && p.profiles.includes("power-saver")
            banner({ icon: "battery-caution", title: at === 5 ? "Plug in now" : "Low battery", value: b.pct + "%", body: b.mins ? "About " + span(b.mins) + " left" : "", urgent: at < 20,
                     acts: can ? [{ label: "Power saver", run: () => Sys.setProfile("power-saver") }] : [] })
            break
        }
    }
    // browser downloads: the speed from how they grow, a banner when one ends
    property var going: []
    property double goingAt: 0
    readonly property var downloads: Sys.downloads
    onDownloadsChanged: {
        const prev = {}, dt = Math.max(0.5, (Date.now() - goingAt) / 1000); goingAt = Date.now()
        for (const d of going) prev[d.path] = d
        const now = downloads.going.map(d => Object.assign({ speed: prev[d.path] ? Math.max(0, (d.bytes - prev[d.path].bytes) / dt) : 0 }, d))
        for (const d of going) if (!now.some(x => x.path === d.path)) {
            const ok = downloads.recent.includes(d.name) || downloads.recent.length > 0 && d.name === "Download"
            if (ready) banner({ icon: ok ? "folder-download" : "dialog-cancel", app: d.from, title: ok && d.name === "Download" ? downloads.recent[0] : d.name, value: ok ? "Downloaded" : "Stopped", tint: ok ? "" : muted,
                                url: ok ? "file://" + d.path.replace(/[^\/]+$/, "") + encodeURIComponent(d.name === "Download" ? downloads.recent[0] : d.name) : "" })
        }
        going = now
    }
    Connections {
        target: Sys
        function onShotChanged() { if (Sys.shot && Date.now() / 1000 - Sys.shot.at < 20) root.showShot(Sys.shot.path) }
    }
    // Bluetooth: who came and who went
    property var bt: []
    function checkBt() {
        const now = BluezQt.Manager.devices.filter(d => d.connected).map(d => ({ name: d.name, icon: d.icon, pct: d.battery ? d.battery.percentage : -1 }))
        if (ready) {
            for (const d of now) if (!bt.some(x => x.name === d.name)) banner({ icon: d.icon || "bluetooth", title: d.name, value: d.pct >= 0 ? d.pct + "%" : "Connected", body: "" })
            for (const d of bt) if (!now.some(x => x.name === d.name)) banner({ icon: "bluetooth-disabled", title: d.name, value: "Disconnected" })
        }
        bt = now
    }
    Timer { id: btSettle; interval: 1200; running: true; onTriggered: root.checkBt() }        // the battery level comes a moment after the device
    Connections { target: BluezQt.Manager; function onDeviceChanged() { btSettle.restart() } function onDeviceRemoved() { btSettle.restart() } function onBluetoothOperationalChanged() { btSettle.restart() } }
    P5Support.DataSource {
        id: exec; engine: "executable"
        onNewData: (src, data) => {
            disconnectSource(src)
            if (src === root.clipShotCmd) { const f = (data["stdout"] || "").trim(); if (f) root.showShot(f) }
        }
    }
    readonly property bool charging: !!battery && battery.status === "Charging"
    readonly property bool micInUse: Sys.privacy.mic.length > 0
    readonly property bool camInUse: Sys.privacy.cam.length > 0
    readonly property bool recording: Sys.privacy.rec.length > 0
    property double recSince: 0
    onRecordingChanged: recSince = recording ? Date.now() : 0
    readonly property var dl: going.length ? going[0] : null
    readonly property bool dlActive: !!dl
    function size(b) {
        const u = ["B", "KB", "MB", "GB"]; let i = 0; b = Number(b) || 0
        while (b >= 1024 && i < 3) { b /= 1024; i++ }
        return (i ? b.toFixed(b < 10 ? 1 : 0) : b.toFixed(0)) + " " + u[i]
    }
    function ago(d) {
        const m = d ? Math.floor((now.getTime() - new Date(d).getTime()) / 60000) : -1
        return m < 0 || isNaN(m) ? "" : m < 1 ? "now" : m < 60 ? m + "m" : m < 1440 ? Math.floor(m / 60) + "h" : Math.floor(m / 1440) + "d"
    }
    function span(m) { const h = Math.floor(m / 60); return h ? h + " h" + (m % 60 ? " " + m % 60 + " min" : "") : m + " min" }
    function untilNext() {               // "Standup in 25 min", "Dentist  Tomorrow  9:00 AM"
        const e = Bus.next, m = e.at ? Math.round((e.at - now.getTime()) / 60000) : -1
        return e.title + (e.at && m <= 0 ? "  now" : e.at && m < 120 ? "  in " + span(m) : "  ·  " + e.when)
    }
    function hms(sec) {
        sec = Math.max(0, Math.floor(sec))
        const h = Math.floor(sec / 3600), m = Math.floor(sec % 3600 / 60), x = sec % 60
        return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(x).padStart(2, "0")
    }
    readonly property string recText: hms((now.getTime() - recSince) / 1000)

    // ---- timer and stopwatch (started from the expanded island) -------------
    readonly property var cfg: Plasmoid.configuration
    readonly property bool timerRunning: Number(cfg.timerEnd) > 0
    readonly property bool timerActive: timerRunning || cfg.timerLeft > 0
    readonly property int timerLeftNow: timerRunning ? Math.max(0, Math.ceil((Number(cfg.timerEnd) - now.getTime()) / 1000)) : cfg.timerLeft
    readonly property real timerProgress: cfg.timerTotal > 0 ? 1 - timerLeftNow / cfg.timerTotal : 0
    readonly property string timerName: cfg.timerLabel || "Timer"
    function startTimer(seconds, label) { cfg.timerTotal = seconds; cfg.timerLeft = 0; cfg.timerLabel = label ? label[0].toUpperCase() + label.slice(1) : ""; cfg.timerEnd = String(Date.now() + seconds * 1000); isOpen = false }
    function pauseTimer() { cfg.timerLeft = timerLeftNow; cfg.timerEnd = "0" }
    function resumeTimer() { cfg.timerEnd = String(Date.now() + cfg.timerLeft * 1000); cfg.timerLeft = 0 }
    function cancelTimer() { cfg.timerEnd = "0"; cfg.timerLeft = 0 }
    function addMinute() {
        cfg.timerTotal = cfg.timerTotal + 60
        timerRunning ? cfg.timerEnd = String(Number(cfg.timerEnd) + 60000) : cfg.timerLeft = cfg.timerLeft + 60
    }
    function checkTimer() {
        if (timerRunning && Number(cfg.timerEnd) <= Date.now()) {
            const total = cfg.timerTotal, name = cfg.timerLabel, late = Date.now() - Number(cfg.timerEnd) > 60000
            cancelTimer()
            banner({ icon: "chronometer", title: name || "Timer done", value: hms(total), body: late ? "Finished while the laptop was asleep" : "", urgent: true, alarm: true,
                     acts: [{ label: "Again", run: () => root.startTimer(total, name) }, { label: "+5 min", run: () => root.startTimer(300, name) }] })
        }
    }
    readonly property bool swActive: cfg.swRunning || Number(cfg.swAcc) > 0
    readonly property double swMs: (Number(cfg.swAcc) || 0) + (cfg.swRunning ? now.getTime() - Number(cfg.swStart) : 0)
    function startSw() { cfg.swStart = String(Date.now()); cfg.swRunning = true; isOpen = false }
    function pauseSw() { cfg.swAcc = String(swMs); cfg.swRunning = false }
    function resetSw() { cfg.swAcc = "0"; cfg.swRunning = false }

    // the Focus card's timer
    readonly property var focusState: Bus.focus
    readonly property bool focusActive: !!focusState && focusState.phase !== "idle"
    readonly property int focusLeft: !focusState ? 0 : (focusState.phase === "focus" || focusState.phase === "break")
                                     ? Math.max(0, Math.round((focusState.endsAt - now.getTime()) / 1000)) : focusState.pausedLeft
    readonly property string focusText: Math.floor(focusLeft / 60) + ":" + String(focusLeft % 60).padStart(2, "0")
    readonly property bool focusBreak: !!focusState && focusState.phase.endsWith("break")

    // ---- notifications and Do Not Disturb ----------------------------------
    NotificationManager.Settings { id: notifSettings }
    readonly property bool dnd: notifSettings.notificationsInhibitedUntil !== undefined
                                && !isNaN(notifSettings.notificationsInhibitedUntil) && notifSettings.notificationsInhibitedUntil > now
    onDndChanged: if (ready) banner({ icon: dnd ? "notifications-disabled" : "notifications", title: "Do Not Disturb", value: dnd ? "On" : "Off", tint: dnd ? "#a78bfa" : "" })

    NotificationManager.Notifications {
        id: notes
        showExpired: true
        showDismissed: false
        showJobs: false
        groupMode: NotificationManager.Notifications.GroupDisabled
        sortMode: NotificationManager.Notifications.SortByDate
        urgencies: NotificationManager.Notifications.LowUrgency | NotificationManager.Notifications.NormalUrgency | NotificationManager.Notifications.CriticalUrgency
    }
    property var seenIds: ({})
    Connections {
        target: notes
        function onRowsInserted(parent, first, last) {
            for (let i = first; i <= last; i++) {
                const ix = notes.index(i, 0)
                const id = notes.data(ix, NotificationManager.Notifications.IdRole)
                if (root.seenIds[id]) continue
                root.seenIds[id] = true
                if (notes.data(ix, NotificationManager.Notifications.TypeRole) !== NotificationManager.Notifications.NotificationType) continue
                const urgent = notes.data(ix, NotificationManager.Notifications.UrgencyRole) === NotificationManager.Notifications.CriticalUrgency
                root.tidyHistory(ix, id)
                if (root.dnd && !urgent) continue
                if (!root.ready) continue
                const app = notes.data(ix, NotificationManager.Notifications.ApplicationNameRole) || ""
                const desk = notes.data(ix, NotificationManager.Notifications.DesktopEntryRole) || ""
                if (desk === "org.kde.spectacle" || app === "Spectacle") {
                    const urls = notes.data(ix, NotificationManager.Notifications.UrlsRole) || []
                    const f = urls.length ? String(urls[0]).replace("file://", "") : ""
                    if (f && /\.(png|jpe?g|webp)$/i.test(f)) root.showShot(decodeURIComponent(f))
                    else exec.connectSource(root.clipShotCmd)     // copied only: take it from the clipboard
                    notes.expire(ix)
                    continue
                }
                root.banner({
                    icon: notes.data(ix, NotificationManager.Notifications.ApplicationIconNameRole) || notes.data(ix, NotificationManager.Notifications.IconNameRole) || "dialog-information",
                    image: notes.data(ix, NotificationManager.Notifications.ImageRole) || "",
                    app: notes.data(ix, NotificationManager.Notifications.ApplicationNameRole) || "",
                    title: notes.data(ix, NotificationManager.Notifications.SummaryRole) || "",
                    body: (notes.data(ix, NotificationManager.Notifications.BodyRole) || "").replace(/<[^>]+>/g, ""),
                    notifId: id, tint: urgent ? root.accent : "", urgent: urgent, acts: root.actionsOf(ix, id),
                    reply: notes.data(ix, NotificationManager.Notifications.HasReplyActionRole) ? (notes.data(ix, NotificationManager.Notifications.ReplyPlaceholderTextRole) || "Reply…") : ""
                })
                root.unseen++
            }
        }
    }
    function tidyHistory(ix, id) {
        const N = NotificationManager.Notifications, get = (i, r) => notes.data(i, r) || "", app = get(ix, N.ApplicationNameRole), sum = get(ix, N.SummaryRole), body = get(ix, N.BodyRole)
        const net = /networkmanagement/i.test(get(ix, N.NotifyRcNameRole)) || app === "Network Management", old = []
        for (let i = 0; i < notes.count; i++) {
            const o = notes.index(i, 0), oid = notes.data(o, N.IdRole)
            if (oid !== id && get(o, N.ApplicationNameRole) === app && get(o, N.SummaryRole) === sum && (net || get(o, N.BodyRole) === body)) old.push(oid)
        }
        if (old.length) Qt.callLater(() => { for (const x of old) { const r = rowOf(notes, x); if (r) notes.close(r) } })
    }
    function rowOf(model, id) {
        for (let i = 0; i < model.count; i++) {
            const ix = model.index(i, 0)
            if (model.data(ix, NotificationManager.Notifications.IdRole) === id) return ix
        }
        return null
    }
    // up to three of the buttons the app gave its notification
    function actionsOf(ix, id) {
        const names = notes.data(ix, NotificationManager.Notifications.ActionNamesRole) || [], labels = notes.data(ix, NotificationManager.Notifications.ActionLabelsRole) || [], out = []
        for (let i = 0; i < names.length && out.length < 3; i++) {
            const n = String(names[i]); if (n === "inline-reply" || !labels[i]) continue
            out.push({ label: String(labels[i]), run: () => { const r = root.rowOf(notes, id); if (r) notes.invokeAction(r, n, NotificationManager.Notifications.Close) } })
        }
        return out
    }
    property bool replying: false
    function sendReply(text) {
        const r = current ? rowOf(notes, current.notifId) : null
        if (r && text.trim()) notes.reply(r, text.trim(), NotificationManager.Notifications.Close)
        replying = false; bannerTimer.stop(); nextBanner()
    }
    function openNotification(id) { const ix = rowOf(notes, id); if (ix) notes.invokeDefaultAction(ix, NotificationManager.Notifications.Close) }
    // a banner that has been shown moves to the history, like a popup timing out
    function expireNotification(id) { const ix = rowOf(notes, id); if (ix) notes.expire(ix) }
    function clearHistory() { for (let i = notes.count - 1; i >= 0; i--) notes.close(notes.index(i, 0)); unseen = 0 }
    property int unseen: 0                 // red dot on the idle pill until you open the island

    // ---- file transfers (copy, move, download...): a live activity -------------
    NotificationManager.Notifications {
        id: jobsModel
        showNotifications: false
        showJobs: true
        showExpired: true
        showDismissed: true
        groupMode: NotificationManager.Notifications.GroupDisabled
        sortMode: NotificationManager.Notifications.SortByDate
    }
    Instantiator {
        id: jobInst
        model: jobsModel
        delegate: QtObject {
            readonly property int row: index
            readonly property var jid: model.notificationId
            readonly property int js: model.jobState
            readonly property int pct: model.percentage || 0
            readonly property string title: model.summary || "Transfer"
            readonly property string app: model.applicationName || ""
            readonly property string icon: model.applicationIconName || "folder-download"
            readonly property bool suspendable: !!model.suspendable
            readonly property bool killable: !!model.killable
            // decide from js itself: other bindings on it may not have updated yet
            onJsChanged: { if (js === root.jobStopped) root.jobDone(this); Qt.callLater(root.updateJob) }
        }
        onObjectAdded: root.updateJob()
        onObjectRemoved: Qt.callLater(root.updateJob)
    }
    readonly property int jobStopped: NotificationManager.Notifications.JobStateStopped
    property var job: null                 // the newest unfinished transfer
    readonly property bool jobActive: !!job
    function updateJob() {
        for (let i = 0; i < jobInst.count; i++) { const o = jobInst.objectAt(i); if (o && o.js !== jobStopped) { job = o; return } }
        job = null
    }
    function jobIndex() { return job ? rowOf(jobsModel, job.jid) : null }
    function jobDone(o) {
        const ix = rowOf(jobsModel, o.jid)
        const err = ix ? jobsModel.data(ix, NotificationManager.Notifications.JobErrorRole) : 0
        if (ready) banner({ icon: o.icon, app: o.app, title: o.title, value: err ? "Failed" : "Done", tint: err ? accent : "#4ade80" })
        const id = o.jid
        Qt.callLater(() => { const j = rowOf(jobsModel, id); if (j) jobsModel.close(j) })
    }
    readonly property color jobTint: "#60a5fa"
    readonly property string jobPctText: job ? job.pct + "%" : ""
    property bool ready: false
    Timer { interval: 4000; running: true; onTriggered: root.ready = true }   // no banners for startup noise

    // ---- what the island shows ---------------------------------------------
    property var queue: []
    property var current: null            // the banner being shown
    function banner(b) { queue = queue.concat([b]); if (!current) nextBanner() }
    function nextBanner() {
        if (current && current.notifId) expireNotification(current.notifId)
        replying = false
        if (!queue.length) { current = null; return }
        current = queue[0]; queue = queue.slice(1)
        isOpen = false; replying = false
        bannerTimer.interval = current.urgent ? 10000 : (current.acts || []).length || current.reply ? 7500 : current.kind === "shot" ? 7000 : current.kind === "charge" ? 3200 : 4500
        bannerTimer.restart()
        if (!dnd || current.alarm) exec.connectSource(soundCmd)
    }
    // ---- screenshots: a thumbnail banner (from Spectacle's notification, the
    // clipboard when it only copied, or a new file in ~/Pictures/Screenshots)
    function shq(x) { return "'" + String(x).replace(/'/g, "'\\''") + "'" }
    property string lastShot: ""
    function showShot(path) {
        if (!path || path === lastShot) return
        lastShot = path
        copiedShot = false
        if (current && current.kind === "shot") { current = null }   // a newer one replaces it
        banner({ kind: "shot", path: path })
    }
    readonly property string clipShotCmd: ': frost-shot; d="${XDG_RUNTIME_DIR:-/tmp}/frost-shots"; mkdir -p "$d"; '
        + 'find "$d" -name "*.png" -mmin +60 -delete; f="$d/Screenshot_$(date +%Y%m%d_%H%M%S).png"; '
        + 'sleep 0.4; wl-paste -t image/png > "$f" 2>/dev/null && [ -s "$f" ] && echo "$f"'
    property bool copiedShot: false
    function copyShot(path) {
        exec.connectSource("wl-copy -t image/png < " + shq(path))
        copiedShot = true
        bannerTimer.restart()
    }
    // a soft pop for each banner (none during Do Not Disturb)
    readonly property string soundFile: Qt.resolvedUrl("../sounds/pop.wav").toString().replace("file://", "")
    readonly property string soundCmd: "(pw-play --volume=0.6 '" + soundFile + "' || paplay '" + soundFile + "') >/dev/null 2>&1 &"
    Timer { id: bannerTimer; interval: 4500; onTriggered: if (!popArea.hovered && !root.replying) root.nextBanner(); else restart() }

    property bool isOpen: false
    property bool visited: true          // opened with the keyboard: stays until the pointer has been on it, or a while has passed
    onIsOpenChanged: if (isOpen && primary === "idle") unseen = 0
    // most important first: the first goes in the pill, the second in a bubble
    readonly property var activities: [recording ? "rec" : "", musicActive ? "music" : "", timerActive ? "timer" : "",
                                       swActive ? "stopwatch" : "", jobActive ? "job" : "", dlActive ? "dl" : "",
                                       focusActive ? "focus" : ""].filter(a => a)
    readonly property string primary: activities.length ? activities[0] : "idle"
    readonly property string secondary: activities.length > 1 ? activities[1] : ""
    // ---- level bar for volume, brightness and other on-screen displays ---------
    property var hud: null                 // {icon, value (-1 = text only), max, text}
    function showHud(icon, value, maxValue, text) {
        hud = { icon: icon || "", value: value, max: maxValue > 0 ? maxValue : 100, text: text || "" }
        hudTimer.restart()
    }
    Timer { id: hudTimer; interval: 1600; onTriggered: root.hud = null }
    onHudChanged: if (hud) bannerTimer.stop(); else if (current) bannerTimer.restart()   // a banner waits its turn
    // Plasma's OSDs arrive through the bridge's OsdBus; the island still loads without it
    Component.onCompleted: {
        try {
            const c = Qt.createQmlObject('import QtQuick; import org.frost.osd; Connections { property var island; target: OsdBus; '
                                       + 'function onShown(icon, value, maxValue, text) { island.showHud(icon, value, maxValue, text) } }', root, "osdbridge")
            c.island = root
        } catch (e) { console.log("Dynamic Island: no OSD bridge, Plasma shows its own OSD") }
    }

    readonly property string mode: hud ? "hud" : current ? "banner" : isOpen ? "expanded" : "compact"

    // sizes per state
    readonly property size compactSize: primary === "music" ? Qt.size(232, pillH) : primary === "focus" ? Qt.size(196, pillH)
                                        : primary === "job" || primary === "dl" ? Qt.size(232, pillH)
                                        : primary === "rec" ? Qt.size(150, pillH)
                                        : primary === "timer" || primary === "stopwatch" ? Qt.size(176, pillH)
                                        : Qt.size(charging || micInUse || camInUse ? 150 : 118, pillH)
    readonly property size targetSize: mode === "hud" ? Qt.size(300, 40)
                                     : mode === "banner" ? (current.kind === "charge" ? Qt.size(300, 44)
                                                          : current.kind === "shot" ? Qt.size(400, 108)
                                                          : Qt.size(current.body || hasActs ? 420 : 340, (current.body ? 84 : 64) + (hasActs ? (current.body ? 50 : 38) : 0)))
                                     : mode === "expanded" ? (primary === "music" ? Qt.size(440, 176) : primary === "focus" ? Qt.size(360, 150)
                                                            : primary === "job" || primary === "dl" ? Qt.size(400, 150)
                                                            : primary === "rec" ? Qt.size(340, 110)
                                                            : primary === "timer" || primary === "stopwatch" ? Qt.size(380, 150)
                                                            : Qt.size(420, 184 + histH))
                                     : compactSize

    readonly property bool hasActs: !!current && !current.kind && ((current.acts || []).length > 0 || !!current.reply)
    readonly property int histRow: 40
    readonly property int histH: notes.count === 0 ? 18 : Math.min(5, notes.count) * histRow

    // ---- shared pieces ---------------------------------------------------------
    component Bars: Row {
        property int count: 6
        property real h: 14
        spacing: 2
        Repeater {
            model: parent.count
            Rectangle {
                anchors.bottom: parent.bottom
                width: 3; radius: 1.5
                // spread the bars over all the values there are (14), whatever the count
                height: Math.max(3, parent.h * Math.min(100, root.bars[Math.floor(index * root.bars.length / parent.count)] || 0) / 100)
                color: index % 2 ? root.accent : Qt.rgba(1, 1, 1, 0.9)
                Behavior on height { NumberAnimation { duration: 70 } }
            }
        }
    }
    component Art: Item {
        property int size: 22
        property int r: size / 2
        width: size; height: size
        Rectangle { id: m; anchors.fill: parent; radius: parent.r; visible: false; layer.enabled: true }
        Image {   // a failed load is tried again a few times ("#rN" skips Qt's cache)
            id: img; anchors.fill: parent; visible: false; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(200, 200); asynchronous: true
            readonly property string url: root.player ? (root.player.artUrl || "") : ""
            property int tries: 0
            onUrlChanged: tries = 0
            source: url ? url + (tries > 0 ? "#r" + tries : "") : ""
            onStatusChanged: if (status === Image.Error && tries < 4) artRetry.restart()
            Timer { id: artRetry; interval: 800; onTriggered: img.tries++ }
        }
        MultiEffect { anchors.fill: parent; source: img; maskEnabled: true; maskSource: m; visible: img.status === Image.Ready }
        Kirigami.Icon { anchors.fill: parent; visible: img.status !== Image.Ready; source: root.player ? (root.player.iconName || "media-default-album") : "media-default-album" }
    }
    // while music leads, the island takes on the colours of the album art: the
    // artwork, heavily blurred, glowing faintly through the black glass
    component ArtGlow: Item {
        id: ag
        property real r: height / 2
        property real strength: 0.35
        property bool show: true
        anchors.fill: parent
        visible: show && root.primary === "music" && root.musicActive && glowImg.status === Image.Ready
        Image { id: glowImg; visible: false; anchors.fill: parent; fillMode: Image.PreserveAspectCrop
                source: root.player ? (root.player.artUrl || "") : ""; sourceSize: Qt.size(64, 64); asynchronous: true }
        Rectangle { id: glowMask; anchors.fill: parent; radius: ag.r; visible: false; layer.enabled: true }
        MultiEffect {
            anchors.fill: parent
            source: glowImg
            autoPaddingEnabled: false
            blurEnabled: true; blur: 1.0; blurMax: 48
            saturation: 0.35
            opacity: ag.strength
            maskEnabled: true; maskSource: glowMask
            Behavior on opacity { NumberAnimation { duration: 400 } }
        }
    }
    component Ring: Item {
        property real progress: 0
        property color tint: root.accent
        width: 20; height: 20
        Canvas {
            anchors.fill: parent
            property real p: parent.progress
            onPChanged: requestPaint()
            onPaint: {
                const c = getContext("2d"); c.reset(); c.lineWidth = 2.5; c.lineCap = "round"
                c.strokeStyle = "rgba(255,255,255,0.15)"; c.beginPath(); c.arc(width / 2, height / 2, width / 2 - 2, 0, 2 * Math.PI); c.stroke()
                c.strokeStyle = parent.tint; c.beginPath(); c.arc(width / 2, height / 2, width / 2 - 2, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * p); c.stroke()
            }
        }
    }
    readonly property real focusProgress: !focusState ? 0 : 1 - focusLeft / Math.max(1, focusState.total || (focusBreak ? 300 : 1500))

    // compact contents (used in the panel and at the start of the morph)
    component CompactContent: Item {
        RowLayout {
            anchors { fill: parent; leftMargin: 6; rightMargin: 12 }
            spacing: 8
            visible: root.primary === "music"
            Art { size: 22 }
            Item { Layout.fillWidth: true }
            Bars { count: 6; h: 14 }
        }
        RowLayout {
            anchors { fill: parent; leftMargin: 10; rightMargin: 14 }
            spacing: 8
            visible: root.primary === "focus"
            Ring { progress: root.focusProgress; tint: root.focusBreak ? "#4ade80" : root.accent }
            Text { text: root.focusBreak ? "Break" : (root.focusState && root.focusState.project ? root.focusState.project : "Focus"); color: root.muted; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
            Text { text: root.focusText; color: root.focusBreak ? "#4ade80" : root.accent; font.family: root.mono; font.pixelSize: 13 }
        }
        RowLayout {
            anchors { fill: parent; leftMargin: 10; rightMargin: 14 }
            spacing: 8
            visible: root.primary === "job"
            Ring { progress: root.job ? root.job.pct / 100 : 0; tint: root.jobTint }
            Text { text: root.job ? root.job.title : ""; color: root.muted; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
            Text { text: root.jobPctText; color: root.jobTint; font.family: root.mono; font.pixelSize: 13 }
        }
        RowLayout {
            anchors { fill: parent; leftMargin: 12; rightMargin: 14 }
            spacing: 8
            visible: root.primary === "rec"
            Rectangle { width: 9; height: 9; radius: 4.5; color: root.accent
                        SequentialAnimation on opacity { running: root.primary === "rec"; loops: Animation.Infinite
                            NumberAnimation { to: 0.25; duration: 650 } NumberAnimation { to: 1; duration: 650 } } }
            Text { text: "REC"; color: root.muted; font.pixelSize: 11; font.letterSpacing: 1.5; Layout.fillWidth: true }
            Text { text: root.recText; color: root.accent; font.family: root.mono; font.pixelSize: 13 }
        }
        RowLayout {
            anchors { fill: parent; leftMargin: 10; rightMargin: 14 }
            spacing: 8
            visible: root.primary === "timer"
            Ring { progress: root.timerProgress; tint: "#fbbf24" }
            Text { text: root.timerRunning ? root.timerName : "Paused"; color: root.muted; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
            Text { text: root.hms(root.timerLeftNow); color: "#fbbf24"; font.family: root.mono; font.pixelSize: 13 }
        }
        RowLayout {
            anchors { fill: parent; leftMargin: 12; rightMargin: 14 }
            spacing: 8
            visible: root.primary === "stopwatch"
            Kirigami.Icon { source: "chronometer"; isMask: true; color: "#fbbf24"; Layout.preferredWidth: 16; Layout.preferredHeight: 16 }
            Text { text: root.cfg.swRunning ? "Stopwatch" : "Paused"; color: root.muted; font.pixelSize: 12; Layout.fillWidth: true }
            Text { text: root.hms(root.swMs / 1000); color: "#fbbf24"; font.family: root.mono; font.pixelSize: 13 }
        }
        RowLayout {
            anchors { fill: parent; leftMargin: 12; rightMargin: 14 }
            spacing: 8
            visible: root.primary === "dl"
            Kirigami.Icon { source: "folder-download"; Layout.preferredWidth: 16; Layout.preferredHeight: 16 }
            Text { text: root.dl ? root.dl.name : ""; color: root.muted; font.pixelSize: 12; elide: Text.ElideMiddle; Layout.fillWidth: true }
            Text { text: root.dl ? root.size(root.dl.bytes) : ""; color: root.jobTint; font.family: root.mono; font.pixelSize: 12 }
        }
        Row {   // privacy dots while another activity fills the pill
            anchors { right: parent.right; top: parent.top; rightMargin: 5; topMargin: 4 }
            spacing: 3
            visible: root.primary !== "idle"
            Rectangle { visible: root.camInUse; width: 5; height: 5; radius: 2.5; color: "#4ade80" }
            Rectangle { visible: root.micInUse; width: 5; height: 5; radius: 2.5; color: "#fb923c" }
        }
        RowLayout {
            anchors.centerIn: parent
            spacing: 8
            visible: root.primary === "idle"
            Kirigami.Icon { visible: root.charging; source: "battery-charging"; Layout.preferredWidth: 14; Layout.preferredHeight: 14; isMask: true; color: "#4ade80" }
            Text { text: Qt.formatTime(root.now, Bus.h24 ? "HH:mm" : "h:mm AP").split(" ")[0]; color: root.text; font.family: root.mono; font.pixelSize: 13 }
            Rectangle { visible: root.camInUse; width: 7; height: 7; radius: 3.5; color: "#4ade80" }
            Rectangle { visible: root.micInUse; width: 7; height: 7; radius: 3.5; color: "#fb923c" }
            Rectangle { visible: root.unseen > 0; width: 7; height: 7; radius: 3.5; color: root.accent }
        }
    }

    // ---- the panel part: the resting pill ------------------------------------
    // The island lives alone in a small panel centred at the top of the screen
    // (windows go below it), so centring it in its own box centres it on screen.
    fullRepresentation: Item {
        id: bar
        Layout.minimumWidth: 288
        Layout.preferredWidth: 288
        Layout.preferredHeight: 40

        // the panel pads its applets; place the pill from the panel window's top
        // edge instead, so it lines up exactly with the floating island above it
        property real winY: 0
        function updateWinY() { winY = mapToItem(null, 0, 0).y }
        onHeightChanged: Qt.callLater(updateWinY)
        Component.onCompleted: Qt.callLater(updateWinY)
        readonly property real centreX: width / 2

        Rectangle {
            id: pill
            width: root.compactSize.width; height: root.pillH
            x: bar.centreX - width / 2 - (root.secondary ? 19 : 0)
            y: root.pillTop - bar.winY
            radius: height / 2
            color: "black"
            border.color: Qt.rgba(1, 1, 1, 0.10)
            opacity: pop.visible ? 0 : 1
            scale: pillMouse.containsMouse && !pop.visible ? 1.05 : 1
            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on width { SpringAnimation { spring: 4; damping: 0.32 } }
            ArtGlow { r: pill.radius; strength: 0.28 }
            CompactContent { anchors.fill: parent }
            MouseArea {
                id: pillMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (m) => { if (m.button === Qt.RightButton && root.openControlCentre()) return; root.visited = true; root.isOpen = true }
                // a touchpad sends a stream of wheel events: open once, don't toggle on every one
                property double lastWheel: 0
                onWheel: (w) => {
                    if (w.angleDelta.y >= 0) return
                    const t = Date.now(), quiet = t - lastWheel > 700
                    lastWheel = t
                    if (quiet) root.openControlCentre()
                }
            }
        }
        Rectangle {   // second activity bubble (a transfer or the focus timer while something else leads)
            visible: root.secondary !== ""
            width: root.pillH; height: root.pillH; radius: width / 2
            x: pill.x + pill.width + 6; y: pill.y
            color: "black"; border.color: Qt.rgba(1, 1, 1, 0.10)
            opacity: pop.visible ? 0 : 1
            Ring { anchors.centerIn: parent
                   visible: ["job", "focus", "timer"].includes(root.secondary)
                   progress: root.secondary === "job" ? (root.job ? root.job.pct / 100 : 0)
                           : root.secondary === "timer" ? root.timerProgress : root.focusProgress
                   tint: root.secondary === "job" ? root.jobTint : root.secondary === "timer" ? "#fbbf24"
                       : root.focusBreak ? "#4ade80" : root.accent }
            Art { anchors.centerIn: parent; size: 20; visible: root.secondary === "music" }
            Rectangle { anchors.centerIn: parent; width: 9; height: 9; radius: 4.5; color: root.accent; visible: root.secondary === "rec" }
            Kirigami.Icon { anchors.centerIn: parent; width: 16; height: 16; visible: ["stopwatch", "dl"].includes(root.secondary)
                            source: root.secondary === "dl" ? "folder-download" : "chronometer"
                            isMask: root.secondary === "stopwatch"; color: "#fbbf24" }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.visited = true; root.isOpen = true } }
        }
    }

    // ---- the floating part: banners and the expanded island ------------------
    readonly property rect scr: Plasmoid.containment && Plasmoid.containment.screenGeometry.width > 0
                                ? Plasmoid.containment.screenGeometry : Qt.rect(0, 0, Screen.width || 1920, Screen.height || 1080)
    // The floating window is only as big as the shape (plus room for the
    // spring's overshoot), so it never blocks clicks on the windows around it.
    // It grows at once and shrinks only after the shape has settled.
    readonly property int padX: 36
    readonly property int padY: 28
    property real popW: 0
    property real popH: 0
    function fitStage(grow) {
        const w = targetSize.width + 2 * padX, h = targetSize.height + padY
        popW = grow ? Math.max(popW, w) : w
        popH = grow ? Math.max(popH, h) : h
    }
    Timer { id: settle; interval: 900; onTriggered: if (root.wantPop) root.fitStage(false) }
    readonly property bool wantPop: mode !== "compact"

    PlasmaCore.Dialog {
        id: pop
        visible: false
        type: PlasmaCore.Dialog.Notification
        backgroundHints: PlasmaCore.Dialog.NoBackground
        flags: Qt.WindowStaysOnTopHint | (root.replying ? 0 : Qt.WindowDoesNotAcceptFocus)
        location: PlasmaCore.Types.Floating
        x: root.scr.x + root.scr.width / 2 - root.popW / 2
        y: root.scr.y + root.pillTop

        mainItem: Item {
            id: stage
            width: root.popW; height: root.popH

            Rectangle {
                id: blob
                anchors.horizontalCenter: parent.horizontalCenter
                y: 0
                // plain values, not bindings: morph() sets the size. A binding to the
                // compact size here stayed alive under the Behavior even after morph()
                // assigned the target, so a change to the compact pill (charging, mic,
                // camera...) while the island was open pulled the width back to the
                // pill's: the island then only grew downwards
                width: 118; height: 32
                radius: Math.min(height / 2, 30)
                color: "black"
                border.color: Qt.rgba(1, 1, 1, 0.10)
                clip: true
                Behavior on width { id: sw; SpringAnimation { spring: 3.2; damping: 0.28; epsilon: 0.5 } }
                Behavior on height { id: sh; SpringAnimation { spring: 3.2; damping: 0.28; epsilon: 0.5 } }
                ArtGlow { r: blob.radius; strength: root.mode === "expanded" ? 0.4 : 0.28
                          show: root.mode === "expanded" || root.mode === "compact" }   // not behind banners / OSDs

                HoverHandler { id: popArea }
                TapHandler {
                    onTapped: {
                        if (root.replying) return
                        if (root.current && root.current.kind === "shot") return   // its thumbnail and buttons do the work
                        if (root.current && root.current.notifId) root.openNotification(root.current.notifId)
                        if (root.current && root.current.url) Qt.openUrlExternally(root.current.url)
                        if (root.current) { bannerTimer.stop(); root.nextBanner() }
                    }
                }

                CompactContent {
                    anchors { top: parent.top; horizontalCenter: parent.horizontalCenter }
                    width: root.compactSize.width; height: root.pillH
                    opacity: 1 - content.opacity
                    visible: opacity > 0
                }

                // contents fade in once the shape is mostly there
                Item {
                    id: content
                    anchors.fill: parent
                    opacity: Math.min(1, Math.max(0, (blob.height - root.pillH - 2) / Math.max(1, root.targetSize.height - root.pillH - 2)))

                    // level bar (volume, brightness...) or a short text (muted, layout...)
                    RowLayout {
                        visible: root.mode === "hud"
                        anchors { fill: parent; leftMargin: 14; rightMargin: 16 }
                        spacing: 12
                        readonly property bool level: !!root.hud && root.hud.value >= 0
                        Kirigami.Icon { Layout.preferredWidth: 18; Layout.preferredHeight: 18; isMask: true; color: root.text
                                        source: root.hud ? root.hud.icon : "" }
                        Rectangle {
                            visible: parent.level
                            Layout.fillWidth: true; height: 6; radius: 3; color: Qt.rgba(1, 1, 1, 0.15)
                            readonly property real frac: root.hud && root.hud.value > 0 ? Math.min(1, root.hud.value / root.hud.max) : 0
                            Rectangle {
                                height: 6; radius: 3; width: parent.width * parent.frac
                                color: root.hud && root.hud.value > 100 ? root.accent : "white"     // red above 100% volume
                                Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }
                        }
                        Text { visible: !parent.level; text: root.hud ? root.hud.text : ""; color: root.text; font.pixelSize: 13
                               elide: Text.ElideRight; Layout.fillWidth: true }
                        Text { visible: parent.level; text: root.hud ? root.hud.value + "%" : ""; color: root.text
                               font.family: root.mono; font.pixelSize: 13; Layout.preferredWidth: 40; horizontalAlignment: Text.AlignRight }
                    }

                    // banner
                    RowLayout {
                        visible: root.mode === "banner" && !root.current.kind
                        anchors { fill: parent; margins: 14; leftMargin: 16; rightMargin: 20; bottomMargin: root.hasActs ? 50 : 14 }
                        spacing: 12
                        Rectangle {
                            Layout.preferredWidth: 40; Layout.preferredHeight: 40; radius: 12
                            color: Qt.rgba(1, 1, 1, 0.08)
                            Kirigami.Icon { anchors.centerIn: parent; width: 26; height: 26; source: root.current ? (root.current.image || root.current.icon) : ""
                                            isMask: /^battery/.test(String(source)); color: root.current && root.current.urgent ? root.accent : root.text }      // (the theme's own battery is too dark on black)
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 1
                            Text { visible: !!(root.current && root.current.app); text: root.current ? (root.current.app || "") : ""; color: root.muted; font.pixelSize: 10; font.letterSpacing: 1 }
                            Text { text: root.current ? (root.current.title || "") : ""; color: root.text; font.pixelSize: 14; elide: Text.ElideRight; Layout.fillWidth: true }
                            Text { visible: !!(root.current && root.current.body); text: root.current ? (root.current.body || "") : ""; color: root.muted; font.pixelSize: 12; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        }
                        Text {
                            visible: !!(root.current && root.current.value)
                            text: root.current ? (root.current.value || "") : ""
                            color: root.current && root.current.tint ? root.current.tint : root.text
                            font.family: root.mono; font.pixelSize: 15
                        }
                    }

                    // the buttons: the app's own, or a line to reply in
                    RowLayout {
                        visible: root.mode === "banner" && root.hasActs
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 12; leftMargin: 68; rightMargin: 16 }
                        height: 28; spacing: 8
                        component Pill_: Rectangle {
                            id: pl
                            property string label
                            property bool strong: false
                            signal hit()
                            implicitWidth: Math.min(150, plT.implicitWidth + 26); implicitHeight: 28; radius: 14; scale: plM.pressed ? 0.95 : 1
                            color: strong ? (plM.containsMouse ? "#F2F2F5" : root.accent) : plM.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.12)
                            Text { id: plT; anchors { fill: parent; leftMargin: 12; rightMargin: 12 } horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: pl.label; elide: Text.ElideRight
                                   color: pl.strong && !plM.containsMouse ? "white" : pl.strong ? "#141414" : root.text; font.pixelSize: 12; font.weight: Font.Medium; textFormat: Text.PlainText }
                            MouseArea { id: plM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pl.hit() }
                        }
                        Pill_ { visible: !!root.current && !!root.current.reply && !root.replying; label: "Reply"; strong: true; onHit: { root.replying = true; bannerTimer.stop(); pop.requestActivate(); replyField.forceActiveFocus() } }
                        Repeater {
                            model: root.current && !root.replying ? root.current.acts || [] : []
                            Pill_ { label: modelData.label; onHit: { const run = modelData.run; if (root.current) root.current.notifId = 0; bannerTimer.stop(); run(); root.nextBanner() } }
                        }
                        Rectangle {
                            visible: root.replying; Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14; color: Qt.rgba(1, 1, 1, 0.06); border.color: Qt.rgba(1, 1, 1, 0.25)
                            TextInput {
                                id: replyField
                                anchors { fill: parent; leftMargin: 12; rightMargin: 12 } verticalAlignment: TextInput.AlignVCenter; clip: true; color: root.text; font.pixelSize: 12; selectionColor: root.accent; selectedTextColor: "white"
                                onVisibleChanged: if (visible) text = ""
                                onAccepted: root.sendReply(text)
                                Keys.onEscapePressed: { root.replying = false; bannerTimer.restart() }
                                Text { visible: !parent.text; anchors { fill: parent } verticalAlignment: Text.AlignVCenter; text: root.current ? root.current.reply || "" : ""; color: root.muted; font.pixelSize: 12 }
                            }
                        }
                        Pill_ { visible: root.replying; label: "Send"; strong: true; onHit: root.sendReply(replyField.text) }
                        Item { Layout.fillWidth: true; visible: !root.replying }
                    }

                    // charger plugged in: a wide, short pill with a battery that fills up
                    RowLayout {
                        id: chargeRow
                        visible: root.mode === "banner" && root.current.kind === "charge"
                        anchors { fill: parent; leftMargin: 18; rightMargin: 14 }
                        spacing: 10
                        property real fill: 0
                        NumberAnimation { id: chargeFill; target: chargeRow; property: "fill"; from: 0; duration: 1100; easing.type: Easing.OutCubic }
                        onVisibleChanged: if (visible) { chargeFill.to = Math.max(0.04, (root.current.pct || 0) / 100); chargeFill.restart() }
                        Text { text: "Charging"; color: root.text; font.pixelSize: 14; Layout.fillWidth: true }
                        Text {
                            text: Math.round(chargeRow.fill * 100) + "%"
                            color: "#4ade80"; font.family: root.mono; font.pixelSize: 15
                        }
                        Item {
                            Layout.preferredWidth: 42; Layout.preferredHeight: 20
                            Rectangle {
                                id: cell
                                width: 38; height: 20; radius: 6
                                color: "transparent"; border.color: Qt.rgba(1, 1, 1, 0.35); border.width: 1.5
                                Rectangle {
                                    x: 3; y: 3; height: parent.height - 6; radius: 3
                                    width: (parent.width - 6) * chargeRow.fill
                                    color: "#4ade80"
                                    SequentialAnimation on opacity {   // a gentle breathing glow while it's up
                                        running: chargeRow.visible; loops: Animation.Infinite
                                        NumberAnimation { to: 0.7; duration: 900; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                                    }
                                }
                                Text { anchors.centerIn: parent; text: "⚡"; color: "white"; font.pixelSize: 11; style: Text.Outline; styleColor: "#14532d" }
                            }
                            Rectangle { x: cell.width + 1; y: 7; width: 3; height: 6; radius: 1.5; color: Qt.rgba(1, 1, 1, 0.35) }
                        }
                    }

                    // screenshot: thumbnail to drag anywhere or click to open; copy / show in folder
                    RowLayout {
                        visible: root.mode === "banner" && root.current.kind === "shot"
                        anchors { fill: parent; margins: 12; leftMargin: 16; rightMargin: 16 }
                        spacing: 14
                        readonly property string url: root.current && root.current.path ? "file://" + root.current.path : ""
                        Rectangle {
                            id: thumb
                            Layout.preferredWidth: 136; Layout.preferredHeight: 84
                            radius: 12; color: Qt.rgba(1, 1, 1, 0.08); clip: true
                            border.color: thumbM.containsMouse ? Qt.rgba(1, 1, 1, 0.45) : Qt.rgba(1, 1, 1, 0.15)
                            scale: thumbM.pressed ? 0.96 : 1
                            Behavior on scale { NumberAnimation { duration: 110 } }
                            Image {
                                id: thumbImg
                                anchors { fill: parent; margins: 1 }
                                source: parent.parent.url; asynchronous: true; cache: false
                                fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(272, 168)
                            }
                            Item {   // what gets dragged: the file itself
                                id: dragProxy
                                width: thumb.width; height: thumb.height
                                Drag.active: thumbM.drag.active
                                Drag.dragType: Drag.Automatic
                                Drag.supportedActions: Qt.CopyAction
                                Drag.mimeData: ({ "text/uri-list": thumb.parent.url + "\r\n" })
                            }
                            MouseArea {
                                id: thumbM
                                anchors.fill: parent
                                hoverEnabled: true; cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                drag.target: dragProxy
                                onPressed: thumbImg.grabToImage(r => { dragProxy.Drag.imageSource = r.url }, Qt.size(136, 84))
                                onClicked: { Qt.openUrlExternally(thumb.parent.url); root.nextBanner() }
                                onReleased: { dragProxy.x = 0; dragProxy.y = 0 }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Text { text: "Screenshot"; color: root.text; font.pixelSize: 15 }
                            Text { text: root.copiedShot ? "Copied to clipboard" : "Drag it anywhere · click to open"
                                   color: root.copiedShot ? "#4ade80" : root.muted; font.pixelSize: 11
                                   elide: Text.ElideRight; Layout.fillWidth: true }
                            RowLayout {
                                Layout.topMargin: 5; spacing: 6
                                component ShotBtn: Rectangle {
                                    id: sb
                                    property string label
                                    signal hit()
                                    implicitWidth: sbT.implicitWidth + 22; implicitHeight: 26; radius: 13
                                    color: sbM.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.12)
                                    scale: sbM.pressed ? 0.94 : 1
                                    Behavior on scale { NumberAnimation { duration: 100 } }
                                    Text { id: sbT; anchors.centerIn: parent; text: sb.label; color: root.text; font.pixelSize: 12 }
                                    MouseArea { id: sbM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sb.hit() }
                                }
                                ShotBtn { label: "Copy"; onHit: root.copyShot(root.current.path) }
                                ShotBtn { label: "Show in Folder"; onHit: { exec.connectSource("dolphin --select " + root.shq(root.current.path) + " >/dev/null 2>&1 &"); root.nextBanner() } }
                            }
                        }
                    }

                    // expanded: music
                    ColumnLayout {
                        visible: root.mode === "expanded" && root.primary === "music"
                        anchors { fill: parent; margins: 18 }
                        spacing: 10
                        RowLayout {
                            spacing: 14
                            Art {
                                size: 64; r: 14
                                MouseArea { anchors.fill: parent; enabled: !!root.player && root.player.canRaise; cursorShape: Qt.PointingHandCursor
                                            onClicked: { root.player.Raise(); root.isOpen = false } }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                Text { text: root.player ? root.player.track : ""; color: root.text; font.pixelSize: 16; elide: Text.ElideRight; Layout.fillWidth: true }
                                Text { text: root.player ? root.player.artist : ""; color: root.muted; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            Bars { count: 8; h: 26 }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            Text { text: root.clock(root.player ? root.player.position : 0); color: root.muted; font.family: root.mono; font.pixelSize: 10 }
                            Rectangle {
                                Layout.fillWidth: true; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.15)
                                Rectangle { height: 4; radius: 2; color: root.accent
                                            width: parent.width * (root.player && root.player.length > 0 ? Math.min(1, root.player.position / root.player.length) : 0) }
                                MouseArea { anchors { fill: parent; topMargin: -6; bottomMargin: -6 }
                                            enabled: !!root.player && root.player.canSeek
                                            onClicked: (e) => root.player.position = e.x / width * root.player.length }
                            }
                            Text { text: root.clock(root.player ? root.player.length : 0); color: root.muted; font.family: root.mono; font.pixelSize: 10 }
                        }
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter; spacing: 26
                            component Btn: Kirigami.Icon {
                                signal hit()
                                Layout.preferredWidth: 22; Layout.preferredHeight: 22; isMask: true
                                color: bm.containsMouse ? root.accent : root.text
                                opacity: enabled ? 1 : 0.3      // greyed when the player can't (e.g. no next track)
                                MouseArea { id: bm; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.hit() }
                            }
                            Btn { source: "media-skip-backward"; enabled: !!root.player && root.player.canGoPrevious; onHit: root.player.Previous() }
                            Btn { source: root.playing ? "media-playback-pause" : "media-playback-start"; onHit: root.player.PlayPause() }
                            Btn { source: "media-skip-forward"; enabled: !!root.player && root.player.canGoNext; onHit: root.player.Next() }
                        }
                    }

                    // expanded: focus
                    RowLayout {
                        visible: root.mode === "expanded" && root.primary === "focus"
                        anchors { fill: parent; margins: 22 }
                        spacing: 18
                        Ring { Layout.preferredWidth: 72; Layout.preferredHeight: 72; width: 72; height: 72; progress: root.focusProgress; tint: root.focusBreak ? "#4ade80" : root.accent }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text { text: root.focusBreak ? "BREAK" : root.focusState && root.focusState.phase.startsWith("paused") ? "PAUSED" : "FOCUS"; color: root.muted; font.pixelSize: 11; font.letterSpacing: 2 }
                            Text { text: root.focusText; color: root.text; font.family: root.mono; font.pixelSize: 36 }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 16
                                Text { text: root.focusState && root.focusState.project ? root.focusState.project : "No project"; color: root.muted; font.pixelSize: 13; elide: Text.ElideRight; Layout.fillWidth: true }
                                Act { text: root.focusState && root.focusState.phase.startsWith("paused") ? "Resume" : "Pause"; onHit: Bus.focusDo("toggle") }
                                Act { text: root.focusBreak ? "Skip" : "Stop"; color: root.muted; onHit: Bus.focusDo("reset") }
                            }
                        }
                    }

                    // expanded: transfer
                    RowLayout {
                        visible: root.mode === "expanded" && root.primary === "job"
                        anchors { fill: parent; margins: 22 }
                        spacing: 18
                        Item {
                            Layout.preferredWidth: 72; Layout.preferredHeight: 72
                            Ring { anchors.fill: parent; width: 72; height: 72; progress: root.job ? root.job.pct / 100 : 0; tint: root.jobTint }
                            Kirigami.Icon { anchors.centerIn: parent; width: 30; height: 30; source: root.job ? root.job.icon : "" }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            Text { text: root.job && root.job.app ? root.job.app.toUpperCase() : "TRANSFER"; color: root.muted; font.pixelSize: 11; font.letterSpacing: 2 }
                            Text { text: root.job ? root.job.title : ""; color: root.text; font.pixelSize: 15; elide: Text.ElideRight; Layout.fillWidth: true }
                            RowLayout {
                                spacing: 14
                                Text { text: root.jobPctText; color: root.jobTint; font.family: root.mono; font.pixelSize: 22 }
                                Item { Layout.fillWidth: true }
                                Text {
                                    visible: !!root.job && root.job.suspendable
                                    text: root.job && root.job.js === NotificationManager.Notifications.JobStateSuspended ? "Resume" : "Pause"
                                    color: jp.containsMouse ? root.accent : root.text; font.pixelSize: 13
                                    MouseArea { id: jp; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: { const ix = root.jobIndex(); if (!ix) return
                                                             root.job.js === NotificationManager.Notifications.JobStateSuspended ? jobsModel.resumeJob(ix) : jobsModel.suspendJob(ix) } }
                                }
                                Text {
                                    visible: !!root.job && root.job.killable
                                    text: "Cancel"; color: jk.containsMouse ? root.accent : root.muted; font.pixelSize: 13
                                    MouseArea { id: jk; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: { const ix = root.jobIndex(); if (ix) jobsModel.killJob(ix) } }
                                }
                            }
                        }
                    }

                    component Act: Text {
                        signal hit()
                        color: am.containsMouse ? root.accent : root.text; font.pixelSize: 13
                        MouseArea { id: am; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.hit() }
                    }

                    // expanded: screen recording
                    RowLayout {
                        visible: root.mode === "expanded" && root.primary === "rec"
                        anchors { fill: parent; margins: 22 }
                        spacing: 16
                        Rectangle { width: 18; height: 18; radius: 9; color: root.accent
                                    SequentialAnimation on opacity { running: root.primary === "rec"; loops: Animation.Infinite
                                        NumberAnimation { to: 0.25; duration: 650 } NumberAnimation { to: 1; duration: 650 } } }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Text { text: "SCREEN RECORDING"; color: root.muted; font.pixelSize: 11; font.letterSpacing: 2 }
                            Text { text: root.recText; color: root.text; font.family: root.mono; font.pixelSize: 30 }
                            Text { text: Sys.privacy.rec.join(", "); color: root.muted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                    }

                    // expanded: timer / stopwatch
                    RowLayout {
                        visible: root.mode === "expanded" && (root.primary === "timer" || root.primary === "stopwatch")
                        readonly property bool isTimer: root.primary === "timer"
                        anchors { fill: parent; margins: 22 }
                        spacing: 18
                        Item {
                            Layout.preferredWidth: 72; Layout.preferredHeight: 72
                            Ring { anchors.fill: parent; width: 72; height: 72; visible: parent.parent.isTimer; progress: root.timerProgress; tint: "#fbbf24" }
                            Kirigami.Icon { anchors.centerIn: parent; width: 34; height: 34; source: "chronometer"; isMask: true; color: "#fbbf24"; visible: !parent.parent.isTimer }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            Text { text: parent.parent.isTimer ? root.timerName.toUpperCase() + (root.timerRunning ? "" : " · PAUSED") : (root.cfg.swRunning ? "STOPWATCH" : "STOPWATCH · PAUSED")
                                   color: root.muted; font.pixelSize: 11; font.letterSpacing: 2 }
                            Text { text: parent.parent.isTimer ? root.hms(root.timerLeftNow) : root.hms(root.swMs / 1000)
                                   color: root.text; font.family: root.mono; font.pixelSize: 34 }
                            RowLayout {
                                spacing: 18
                                Act { visible: parent.parent.parent.isTimer; text: root.timerRunning ? "Pause" : "Resume"
                                      onHit: root.timerRunning ? root.pauseTimer() : root.resumeTimer() }
                                Act { visible: parent.parent.parent.isTimer; text: "+1 min"; onHit: root.addMinute() }
                                Act { visible: parent.parent.parent.isTimer; text: "Cancel"; color: root.muted; onHit: root.cancelTimer() }
                                Act { visible: !parent.parent.parent.isTimer; text: root.cfg.swRunning ? "Pause" : "Resume"
                                      onHit: root.cfg.swRunning ? root.pauseSw() : root.startSw() }
                                Act { visible: !parent.parent.parent.isTimer; text: "Reset"; color: root.muted; onHit: root.resetSw() }
                                Item { Layout.fillWidth: true }      // lets the column take the room, so timer and stopwatch line up
                            }
                        }
                    }

                    // expanded: browser download
                    RowLayout {
                        visible: root.mode === "expanded" && root.primary === "dl"
                        anchors { fill: parent; margins: 22 }
                        spacing: 18
                        Kirigami.Icon { Layout.preferredWidth: 48; Layout.preferredHeight: 48; source: "folder-download" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 5
                            Text { text: root.dl ? root.dl.from.toUpperCase() + " · DOWNLOADING" : ""; color: root.muted; font.pixelSize: 11; font.letterSpacing: 2 }
                            Text { text: root.dl ? root.dl.name : ""; color: root.text; font.pixelSize: 15; elide: Text.ElideMiddle; Layout.fillWidth: true }
                            Rectangle {   // the browser doesn't say the total size: a moving sheen instead of a percentage
                                id: dlTrack
                                Layout.fillWidth: true; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.12); clip: true
                                Rectangle {
                                    id: sheen
                                    width: dlTrack.width * 0.3; height: 4; radius: 2; color: root.jobTint
                                    NumberAnimation on x { from: -sheen.width; to: dlTrack.width; duration: 1400; loops: Animation.Infinite; running: root.primary === "dl" }
                                }
                            }
                            Text { text: root.dl ? root.size(root.dl.bytes) + (root.dl.speed > 0 ? "  ·  " + root.size(root.dl.speed) + "/s" : "") : ""
                                   color: root.jobTint; font.family: root.mono; font.pixelSize: 13 }
                        }
                    }

                    // expanded: idle overview
                    ColumnLayout {
                        visible: root.mode === "expanded" && root.primary === "idle"
                        anchors { fill: parent; margins: 18 }
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                spacing: 0
                                Text { text: Qt.formatDate(root.now, "dddd"); color: root.text; font.pixelSize: 18 }
                                Text { text: Qt.formatDate(root.now, "d MMMM"); color: root.muted; font.pixelSize: 12 }
                                Text { visible: !!Bus.next; text: Bus.next ? root.untilNext() : ""; color: root.text; font.pixelSize: 11; elide: Text.ElideRight; Layout.maximumWidth: 190; Layout.topMargin: 2; textFormat: Text.PlainText }
                            }
                            Item { Layout.fillWidth: true }
                            ColumnLayout {
                                spacing: 1
                                Text { Layout.alignment: Qt.AlignRight; color: root.text; font.pixelSize: 12; visible: !!Bus.weather
                                       text: Bus.weather ? Bus.weather.temp + "°  " + Bus.weather.words[0] + Bus.weather.words.slice(1).toLowerCase() : "" }
                                Text { Layout.alignment: Qt.AlignRight; color: root.muted; font.pixelSize: 11; visible: !!root.battery
                                       text: root.battery ? (root.charging ? "⚡ " : "") + root.battery.pct + "%" + (root.battery.mins ? "  ·  " + root.span(root.battery.mins) + (root.charging ? " to full" : " left") : "") : "" }
                                Text { Layout.alignment: Qt.AlignRight; color: root.muted; font.pixelSize: 11; visible: text.length > 0; elide: Text.ElideRight; Layout.maximumWidth: 230
                                       text: root.bt.map(d => d.name + (d.pct >= 0 ? " " + d.pct + "%" : "")).join(", ") }
                                Text { Layout.alignment: Qt.AlignRight; color: "#fb923c"; font.pixelSize: 11; visible: root.micInUse
                                       text: "Mic in use: " + Sys.privacy.mic.join(", ") }
                                Text { Layout.alignment: Qt.AlignRight; color: "#4ade80"; font.pixelSize: 11; visible: root.camInUse
                                       text: "Camera in use: " + Sys.privacy.cam.join(", ") }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: Qt.rgba(1, 1, 1, 0.08) }
                        RowLayout {   // start a timer or the stopwatch
                            Layout.fillWidth: true; spacing: 6
                            component Chip: Rectangle {
                                id: chip
                                property string label
                                signal hit()
                                signal wheel(int d)
                                implicitWidth: ct.implicitWidth + 18; implicitHeight: 26; radius: 13
                                color: cm2.containsMouse ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(1, 1, 1, 0.07)
                                border.color: Qt.rgba(1, 1, 1, 0.10)
                                Text { id: ct; anchors.centerIn: parent; text: chip.label; color: root.text; font.pixelSize: 12 }
                                MouseArea { id: cm2; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: chip.hit(); onWheel: (w) => chip.wheel(w.angleDelta.y) }
                            }
                            Kirigami.Icon { source: "chronometer"; isMask: true; color: "#fbbf24"; Layout.preferredWidth: 16; Layout.preferredHeight: 16 }
                            Chip { label: "1m"; onHit: root.startTimer(60) }
                            Chip { label: "5m"; onHit: root.startTimer(300) }
                            Chip { label: "10m"; onHit: root.startTimer(600) }
                            Chip { label: "25m"; onHit: root.startTimer(1500) }
                            Chip {   // scroll to change, click to start
                                label: root.cfg.customMinutes + "m ↕"
                                onHit: root.startTimer(root.cfg.customMinutes * 60)
                                onWheel: (d) => root.cfg.customMinutes = Math.max(1, Math.min(180, root.cfg.customMinutes + (d > 0 ? 1 : -1)))
                            }
                            Item { Layout.fillWidth: true }
                            Chip { label: "Stopwatch"; onHit: root.startSw() }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: Qt.rgba(1, 1, 1, 0.08) }
                        RowLayout {
                            Layout.fillWidth: true
                            Text { text: root.dnd ? "NOTIFICATIONS · DO NOT DISTURB" : "NOTIFICATIONS"; color: root.muted; font.pixelSize: 10; font.letterSpacing: 1.5; Layout.fillWidth: true }
                            Text { visible: notes.count > 0; text: "Clear all"; color: cl.containsMouse ? root.accent : root.muted; font.pixelSize: 11
                                   MouseArea { id: cl; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                               onClicked: root.clearHistory() } }
                        }
                        ListView {
                            Layout.fillWidth: true
                            Layout.preferredHeight: notes.count === 0 ? 0 : root.histH
                            visible: notes.count > 0
                            clip: true
                            model: notes
                            boundsBehavior: Flickable.StopAtBounds
                            delegate: Item {
                                id: row
                                required property int index
                                required property var model
                                width: ListView.view.width; height: root.histRow
                                Rectangle { anchors { fill: parent; topMargin: 1; bottomMargin: 1 } radius: 10; color: rm.containsMouse ? Qt.rgba(1, 1, 1, 0.06) : "transparent" }
                                MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: notes.invokeDefaultAction(notes.index(row.index, 0), NotificationManager.Notifications.Close) }
                                RowLayout {
                                    anchors { fill: parent; leftMargin: 6; rightMargin: 8 }
                                    spacing: 10
                                    Kirigami.Icon { Layout.preferredWidth: 20; Layout.preferredHeight: 20; source: row.model.applicationIconName || "dialog-information" }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 0
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; color: root.text; font.pixelSize: 12
                                               text: (row.model.applicationName ? row.model.applicationName + "  ·  " : "") + (row.model.summary || "") }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; color: root.muted; font.pixelSize: 11; visible: text.length > 0
                                               text: (row.model.body || "").replace(/<[^>]+>/g, "").replace(/\s+/g, " ") }
                                    }
                                    Text { visible: !rm.containsMouse && !xm.containsMouse; text: root.ago(row.model.updated || row.model.created); color: root.muted; font.pixelSize: 10 }
                                    Kirigami.Icon {   // dismiss
                                        visible: rm.containsMouse || xm.containsMouse
                                        Layout.preferredWidth: 14; Layout.preferredHeight: 14
                                        source: "window-close-symbolic"; isMask: true
                                        color: xm.containsMouse ? root.accent : root.muted
                                        MouseArea { id: xm; anchors.fill: parent; anchors.margins: -6; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: notes.close(notes.index(row.index, 0)) }
                                    }
                                }
                            }
                        }
                        Text { visible: notes.count === 0; text: "Nothing new"; color: root.muted; font.pixelSize: 12 }
                        Item { Layout.fillHeight: true }
                    }
                }
            }
        }
    }

    // morph: open the floating island at the pill's size, then grow it;
    // shrink back to the pill before hiding it
    onTargetSizeChanged: morph()
    onWantPopChanged: morph()
    function morph() {
        if (wantPop) {
            if (!pop.visible) {
                sw.enabled = false; sh.enabled = false
                blob.width = compactSize.width; blob.height = pillH
                sw.enabled = true; sh.enabled = true
                popW = 0; popH = 0
                fitStage(true)
                pop.visible = true
            } else fitStage(true)
            blob.width = targetSize.width; blob.height = targetSize.height
            settle.restart()
            collapseCheck.restart()
        } else if (pop.visible) {
            blob.width = compactSize.width; blob.height = pillH
            hideTimer.restart()
        }
    }
    Timer { id: hideTimer; interval: 450; onTriggered: if (!root.wantPop) pop.visible = false }

    // Guard: now and then the floating window kept an older width while it got
    // taller, so the shape was cut at the sides and only grew downwards. While
    // the island is out, check that the window and the shape are where they
    // should be and put them right (logged as "Dynamic Island: size guard").
    Timer {
        id: sizeGuard
        interval: 250; repeat: true
        running: pop.visible && root.wantPop
        onTriggered: {
            if (Math.abs(pop.width - root.popW) > 1 || Math.abs(pop.height - root.popH) > 1) {
                console.log("Dynamic Island: size guard: window", pop.width + "x" + pop.height,
                            "wanted", root.popW + "x" + root.popH, "mode", root.mode)
                pop.width = root.popW; pop.height = root.popH
            }
            // the shape: once its spring has stopped it must be at the target
            if (!sw.animation.running && !sh.animation.running && !settle.running
                && (Math.abs(blob.width - root.targetSize.width) > 1 || Math.abs(blob.height - root.targetSize.height) > 1)) {
                console.log("Dynamic Island: size guard: shape", blob.width + "x" + blob.height,
                            "wanted", root.targetSize.width + "x" + root.targetSize.height, "mode", root.mode)
                blob.width = root.targetSize.width; blob.height = root.targetSize.height
            }
        }
    }

    // the expanded island closes when the pointer is no longer over it
    Timer {
        id: collapseCheck; interval: 1500; repeat: true
        running: root.isOpen
        property int waited: 0
        onRunningChanged: waited = 0
        onTriggered: { if (popArea.hovered) root.visited = true; else if (root.visited || ++waited >= 6) root.isOpen = false }
    }
}
