// Music: appears only while something is playing (and for 30 s after you
// pause, so you can resume). Shows the track's artwork (for videos too: only
// the thumbnail, never the video), a blurred artwork glow behind the glass,
// live beat bars, a seekable progress bar and shuffle / previous / play-pause /
// next / repeat. Works with Spotify, browsers and any MPRIS player. And the phone's music,
// live through Frost Link, with a "Phone" label beside the song; its buttons work there, too.
// With music on both, click the label to change to the other.
// The beat bars come from beats.py (cava, local only); it runs only while
// this widget is showing music and stops itself when idle.
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.mpris as Mpris
import "../../../../../frost/bus"

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation

    Mpris.Mpris2Model { id: mpris }
    readonly property var player: mpris.currentPlayer
    readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing
    // KDE Connect shows the phone's players here, too: the same music, so it gets the same label
    readonly property bool mirror: !!player && /kdeconnect/i.test(player.desktopEntry || "")
    readonly property bool has: !!player && (player.track || "").length > 0 && !(mirror && far)
    property double lastPlaying: 0
    property double now: Date.now()
    readonly property bool here: has && (playing || now - lastPlaying < 30000)
    onPlayingChanged: { lastPlaying = Date.now(); other = false }

    // ---- the phone's music: {title, artist, player, playing, position, duration, at, artFile, canPrev…}, or null
    readonly property var far: Sys.link && Sys.link.media && Sys.link.media.title ? Sys.link.media : null
    property var guess: null                    // what was just pressed, until the phone says it itself
    onFarChanged: guess = null
    Timer { id: guessed; interval: 3000; onTriggered: root.guess = null }
    readonly property bool farPlaying: !!far && (guess && guess.playing !== undefined ? guess.playing : far.playing === true)
    property double lastFar: 0
    onFarPlayingChanged: { lastFar = Date.now(); if (!guess) other = false }
    readonly property bool there: !!far && (farPlaying || now - lastFar < 30000)
    property bool other: false                  // music on both, and the other one was asked for
    readonly property bool both: here && !mirror && there
    // the card is for the phone: nothing plays here, or only the phone does
    readonly property bool away: there && (!here || (farPlaying && !playing) !== (both && other))
    readonly property bool active: here || there
    readonly property string where: away || mirror && has ? "Phone" : both ? "Laptop" : ""
    readonly property real farPos: !far ? 0 : guess && guess.ms !== undefined ? guess.ms : Math.min(far.duration || 1e12, far.position + (far.playing ? Math.max(0, now - far.at) : 0))
    property string note: ""
    Timer { id: noteOff; interval: 4000; onTriggered: root.note = "" }
    function press(action, ms) {
        const x = new XMLHttpRequest()
        x.onreadystatechange = () => { if (x.readyState === XMLHttpRequest.DONE && x.status !== 200) { root.guess = null; root.note = x.status === 503 ? "The phone isn't listening" : "Frost Link didn't answer"; noteOff.restart() } }
        x.open("POST", "http://127.0.0.1:47830/phone/do/" + action); x.send(ms === undefined ? "" : String(Math.round(ms)))
        if (action === "play-pause") guess = { playing: !farPlaying, ms: farPlaying ? farPos : undefined }
        if (action === "seek") guess = { ms: ms }
        guessed.restart()
    }

    // ---- what is on the card, wherever it plays (times in microseconds, like MPRIS)
    readonly property bool on: away ? farPlaying : playing
    readonly property real length: away ? (far.duration || 0) * 1000 : has ? player.length : 0
    readonly property real pos: away ? farPos * 1000 : has ? player.position : 0
    readonly property bool canSeek: length > 0 && (away ? far.canSeek !== false : has && player.canSeek)
    function seekTo(us) { if (away) press("seek", us / 1000); else if (has) player.position = us }

    Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: root.has || !!root.far
            onTriggered: { root.now = Date.now(); if (root.playing) { root.lastPlaying = root.now; root.player.updatePosition() } } }

    // "Mozilla Firefox_firefox" (snap) -> "Firefox"
    readonly property string source: {
        const id = away ? (far.player || "") : player ? (player.identity || "") : ""
        return id.split("_")[0].replace(/^Mozilla\s+/, "")
    }
    // Album art. Players hand over a file:// or http(s) URL; snap Firefox writes a
    // fresh PNG per track to ~/snap/firefox/common/.mozilla/firefox/firefox-mpris/.
    // If a load fails (file not there yet, network hiccup) try again a few times;
    // the "#rN" suffix makes Qt skip its cached failure without changing the file.
    readonly property string artUrl: away ? (far.artFile ? "file://" + far.artFile : "") : player ? (player.artUrl || "") : ""
    property int artTry: 0
    onArtUrlChanged: artTry = 0
    readonly property string artSource: artUrl ? artUrl + (artTry > 0 ? "#r" + artTry : "") : ""
    Timer { id: artRetry; interval: 800; onTriggered: root.artTry++ }
    function artStatus(s) { if (s === Image.Error && artTry < 4) artRetry.restart() }

    function clock(us) {
        const s = Math.max(0, Math.floor((us || 0) / 1000000))
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }

    // ---- beat bars -----------------------------------------------------------
    readonly property int barCount: 28
    property var bars: Array(barCount).fill(0)
    property double lastStart: 0
    property bool busy: false            // one request at a time, however slow the helper is
    readonly property string helper: "setsid python3 '" + Qt.resolvedUrl("../code/beats.py").toString().replace("file://", "") + "' >/dev/null 2>&1 &"
    P5Support.DataSource { id: exec; engine: "executable"; onNewData: (s) => disconnectSource(s) }
    Timer {
        interval: 50; repeat: true
        running: root.playing && root.here && !root.away && !root.mirror && !Desk.covered      // (only this laptop's own sound can be measured)
        onTriggered: {
            if (root.busy) return
            root.busy = true
            const xhr = new XMLHttpRequest()
            xhr.onreadystatechange = () => {
                if (xhr.readyState !== XMLHttpRequest.DONE) return
                root.busy = false
                if (xhr.status === 200) { try { const v = JSON.parse(xhr.responseText); if (v.length) root.bars = v } catch (e) {} }
                else if (Date.now() - root.lastStart > 5000) { root.lastStart = Date.now(); exec.connectSource(root.helper) }
            }
            xhr.open("GET", "http://127.0.0.1:47821/"); xhr.send()
        }
        onRunningChanged: if (!running) root.bars = Array(root.barCount).fill(0)
    }

    fullRepresentation: GlassCard {
        id: card
        Layout.minimumWidth: 480; Layout.preferredWidth: 560
        Layout.minimumHeight: 256; Layout.preferredHeight: 272
        shown: root.active ? 1 : 0
        Style { id: st }

        // rounded mask shared by the artwork and the glow
        Rectangle { id: cardMask; anchors.fill: parent; radius: card.radius; visible: false; layer.enabled: true }

        Image {   // the artwork itself, used as a source only
            id: art
            visible: false
            source: root.artSource
            onStatusChanged: root.artStatus(status)
            asynchronous: true; cache: true
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(400, 400)
        }

        MultiEffect {   // blurred artwork glow behind the glass
            anchors.fill: parent
            source: art
            visible: art.status === Image.Ready
            opacity: 0.35
            autoPaddingEnabled: false        // keep the glow inside the card
            blurEnabled: true; blur: 1.0; blurMax: 64
            saturation: 0.2
            maskEnabled: true; maskSource: cardMask
        }
        Rectangle { anchors.fill: parent; radius: card.radius; color: Qt.rgba(10/255, 10/255, 14/255, 0.45) }

        component Ctl: Rectangle {
            id: c
            property string icon
            property bool on: false
            property bool big: false
            signal hit()
            Layout.preferredWidth: big ? 48 : 34; Layout.preferredHeight: Layout.preferredWidth
            radius: width / 2
            color: big ? (ma.containsMouse ? "#ff3358" : st.accent) : (ma.containsMouse ? st.hover : "transparent")
            scale: ma.pressed ? 0.92 : 1
            opacity: enabled ? 1 : 0.3          // greyed when the player can't (e.g. no next track)
            Behavior on scale { NumberAnimation { duration: 90 } }
            Kirigami.Icon {
                anchors.centerIn: parent
                width: c.big ? 22 : 18; height: width
                isMask: true; source: c.icon
                color: c.big ? "white" : (c.on ? st.accent : st.text)
            }
            MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: c.hit() }
        }

        RowLayout {
            anchors { fill: parent; margins: st.pad }
            spacing: 18

            // artwork (thumbnail only, also for videos)
            Item {
                Layout.preferredWidth: 176; Layout.preferredHeight: 176
                Layout.alignment: Qt.AlignVCenter
                Rectangle { id: artMask; anchors.fill: parent; radius: 22; visible: false; layer.enabled: true }
                Rectangle { anchors.fill: parent; radius: 22; color: st.faint; border.color: st.border }
                MultiEffect {
                    anchors.fill: parent
                    source: art
                    visible: art.status === Image.Ready
                    maskEnabled: true; maskSource: artMask
                }
                Kirigami.Icon {
                    anchors.centerIn: parent; width: 64; height: 64
                    visible: art.status !== Image.Ready
                    source: root.away ? "smartphone" : root.player ? (root.player.iconName || "media-default-album") : "media-default-album"
                }
            }

            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                spacing: 4

                RowLayout {   // source chip
                    spacing: 6
                    Rectangle { width: 7; height: 7; radius: 3.5; color: root.on ? st.accent : st.muted
                        SequentialAnimation on opacity { running: root.on && root.active && !Desk.covered; loops: Animation.Infinite
                            NumberAnimation { to: 0.3; duration: 700 } NumberAnimation { to: 1; duration: 700 } } }
                    Text { text: root.note || (root.on ? "NOW PLAYING" : "PAUSED") + (root.source ? "  ·  " + root.source.toUpperCase() : "")
                           color: root.note ? st.accent : st.muted; font.pixelSize: 10; font.letterSpacing: 1.5 }
                }
                RowLayout {   // the song, and beside it where it plays
                    Layout.fillWidth: true; Layout.topMargin: 2; spacing: 10
                    Text { text: root.away ? root.far.title : root.player ? root.player.track : ""; color: st.text; font.pixelSize: 20; elide: Text.ElideRight; textFormat: Text.PlainText
                           Layout.fillWidth: true; Layout.maximumWidth: implicitWidth + 1 }
                    Rectangle {
                        visible: root.where !== ""
                        implicitWidth: tagRow.implicitWidth + 18; implicitHeight: 22; radius: 11
                        color: tagM.containsMouse && root.both ? st.hover : st.accentSoft; border.color: Qt.rgba(242/255, 29/255, 67/255, 0.45)
                        Row {
                            id: tagRow; anchors.centerIn: parent; spacing: 5
                            Kirigami.Icon { anchors.verticalCenter: parent.verticalCenter; width: 13; height: 13; isMask: true; color: st.text; source: root.where === "Phone" ? "smartphone-symbolic" : "computer-laptop-symbolic" }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: root.where; color: st.text; font.pixelSize: 11 }
                        }
                        MouseArea { id: tagM; anchors.fill: parent; hoverEnabled: true; enabled: root.both; cursorShape: Qt.PointingHandCursor; onClicked: root.other = !root.other }
                    }
                    Item { Layout.fillWidth: true }
                }
                Text { text: root.away ? (root.far.artist || root.far.player || "") : root.player ? root.player.artist : ""; textFormat: Text.PlainText; color: st.text; opacity: 0.8; font.pixelSize: 13; elide: Text.ElideRight; Layout.fillWidth: true }
                Text { visible: text.length > 0; text: !root.away && root.player ? (root.player.album || "") : ""; textFormat: Text.PlainText; color: st.muted; font.pixelSize: 11; elide: Text.ElideRight; Layout.fillWidth: true }

                // beat bars: rounded cylinders, red at the base fading to white
                Item { visible: !beats.visible; Layout.fillHeight: true }
                Row {
                    id: beats
                    visible: !root.away && !root.mirror
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Layout.minimumHeight: 40
                    spacing: 3
                    readonly property real barW: (width - spacing * (root.barCount - 1)) / root.barCount
                    Repeater {
                        model: root.barCount
                        Item {
                            width: beats.barW; height: beats.height
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: Math.max(width, parent.height * Math.min(100, root.bars[index] || 0) / 100)
                                radius: width / 2
                                gradient: Gradient {
                                    GradientStop { position: 0; color: st.fill }
                                    GradientStop { position: 1; color: "#F21D43" }
                                }
                                opacity: root.playing ? 0.95 : 0.35
                                Behavior on height { NumberAnimation { duration: 70 } }
                            }
                        }
                    }
                }

                // progress: click or drag to seek (the time follows while dragging)
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text { text: root.clock(seek.dragRatio >= 0 ? seek.dragRatio * root.length : root.pos)
                           color: seek.dragRatio >= 0 ? st.text : st.muted; font.family: st.mono; font.pixelSize: 10 }
                    Rectangle {
                        id: seek
                        Layout.fillWidth: true; height: seekMa.containsMouse || seekMa.pressed ? 6 : 4; radius: height / 2; color: st.hover
                        Behavior on height { NumberAnimation { duration: 120 } }
                        readonly property real ratio: root.length > 0 ? root.pos / root.length : 0
                        property real dragRatio: -1           // while dragging, and until the player catches up
                        readonly property real shown: Math.min(1, dragRatio >= 0 ? dragRatio : ratio)
                        Rectangle { width: parent.width * seek.shown; height: parent.height; radius: parent.radius; color: st.accent }
                        Rectangle {   // knob
                            visible: seekMa.enabled && (seekMa.containsMouse || seekMa.pressed)
                            width: 12; height: 12; radius: 6; color: st.text
                            anchors.verticalCenter: parent.verticalCenter
                            x: parent.width * seek.shown - width / 2
                        }
                        Timer { id: seekSettle; interval: 1200; onTriggered: seek.dragRatio = -1 }
                        MouseArea {
                            id: seekMa
                            anchors { fill: parent; topMargin: -8; bottomMargin: -8 }
                            enabled: root.canSeek
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: Qt.PointingHandCursor
                            function at(x) { return Math.max(0, Math.min(1, x / width)) }
                            onPressed: (e) => { seekSettle.stop(); seek.dragRatio = at(e.x) }
                            onPositionChanged: (e) => { if (pressed) seek.dragRatio = at(e.x) }
                            onReleased: (e) => { seek.dragRatio = at(e.x); root.seekTo(seek.dragRatio * root.length); seekSettle.restart() }
                            onCanceled: seek.dragRatio = -1
                        }
                    }
                    Text { text: root.clock(root.length); color: st.muted; font.family: st.mono; font.pixelSize: 10 }
                }

                // controls
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 14
                    // shuffle and repeat are three-way (Unknown = the player doesn't support it, e.g. some browsers)
                    Ctl {
                        icon: "media-playlist-shuffle"; visible: !root.away
                        enabled: !!root.player && root.player.shuffle !== Mpris.ShuffleStatus.Unknown
                        on: !!root.player && root.player.shuffle === Mpris.ShuffleStatus.On
                        onHit: root.player.shuffle = root.player.shuffle === Mpris.ShuffleStatus.On ? Mpris.ShuffleStatus.Off : Mpris.ShuffleStatus.On
                    }
                    Ctl { icon: "media-skip-backward"; enabled: root.away ? root.far.canPrev !== false : root.has && root.player.canGoPrevious; onHit: root.away ? root.press("previous") : root.player.Previous() }
                    Ctl { icon: root.on ? "media-playback-pause" : "media-playback-start"; big: true; onHit: root.away ? root.press("play-pause") : root.player.PlayPause() }
                    Ctl { icon: "media-skip-forward"; enabled: root.away ? root.far.canNext !== false : root.has && root.player.canGoNext; onHit: root.away ? root.press("next") : root.player.Next() }
                    Ctl {
                        icon: root.player && root.player.loopStatus === Mpris.LoopStatus.Track ? "media-playlist-repeat-song" : "media-playlist-repeat"; visible: !root.away
                        enabled: !!root.player && root.player.loopStatus !== Mpris.LoopStatus.Unknown
                        on: !!root.player && (root.player.loopStatus === Mpris.LoopStatus.Playlist || root.player.loopStatus === Mpris.LoopStatus.Track)
                        onHit: root.player.loopStatus = root.player.loopStatus === Mpris.LoopStatus.None ? Mpris.LoopStatus.Playlist
                                                     : root.player.loopStatus === Mpris.LoopStatus.Playlist ? Mpris.LoopStatus.Track : Mpris.LoopStatus.None
                    }
                }
            }
        }
    }
}
