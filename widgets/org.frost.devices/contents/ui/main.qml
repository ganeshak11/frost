// Device Ecosystem, in the Quick Controls style: three glass modules.
//   This laptop   how it's online (Wi-Fi / Ethernet, network name) and its local IP
//   Phone         your KDE Connect phone: reachable or not, battery, and round
//                 buttons to send it files or what you copied, and to ring it
//   Tailscale     your private network: this laptop's address and up to three of
//                 your other devices (online with their address, or last seen); click
//                 its bubble to switch it on or off
// A light bubble means connected. Click an address to copy it. Drag files onto
// the phone module to send them (like AirDrop).
// Everything comes live from Frost's helper.
import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import "../../../../../frost/bus"
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation

    function ago(iso) {
        if (!iso) return "offline"
        const m = Math.round((Date.now() - new Date(iso)) / 60000)
        return m < 1 ? "just now" : m < 60 ? m + "m ago" : m < 1440 ? Math.round(m / 60) + "h ago" : Math.round(m / 1440) + "d ago"
    }

    // the phone to show (the reachable ones come first), and what it told Frost Link over Tailscale: battery, music, screen time
    readonly property var phone: Sys.phone.length ? Sys.phone[0] : null
    readonly property var fl: Sys.link
    readonly property bool kdcOn: !!phone && phone.reachable
    readonly property int phonePct: kdcOn && phone.battery >= 0 ? phone.battery : fl && fl.battery ? fl.battery.pct : -1
    readonly property bool phoneCharging: kdcOn && phone.battery >= 0 ? phone.charging : !!(fl && fl.battery && fl.battery.charging)
    function dur(secs) {
        secs = Math.round(secs || 0)
        const h = Math.floor(secs / 3600), m = Math.floor(secs % 3600 / 60)
        return h ? h + "h " + (m < 10 ? "0" : "") + m + "m" : m + "m"
    }
    readonly property bool online: Sys.net.connected && Sys.net.ip !== ""
    readonly property var ts: Sys.tailscale
    readonly property bool tsOn: ts.state === "on"

    property string copied: ""                   // the address just copied, for a moment
    Timer { id: copiedTimer; interval: 1400; onTriggered: root.copied = "" }
    function copy(text) { if (text) { Sys.run("printf %s " + Sys.q(text) + " | wl-copy"); copied = text; copiedTimer.restart() } }

    // straight to KDE Connect; addresses, not paths, so any file name works
    function ask(what, method, arg) { if (phone) Sys.run("qdbus6 org.kde.kdeconnect /modules/kdeconnect/devices/" + phone.id + "/" + what + " org.kde.kdeconnect.device." + what + "." + method + (arg ? " " + Sys.q(arg) : "")) }
    property string did: ""                      // what was just sent, for a moment
    Timer { id: didTimer; interval: 1800; onTriggered: root.did = "" }
    function tell(t) { did = t; didTimer.restart() }
    function send(urls) {
        const f = urls.map(u => String(u)).filter(u => u.startsWith("file://"))
        for (const u of f) ask("share", "shareUrl", u)
        if (f.length) tell((f.length === 1 ? "Sent to " : f.length + " files sent to ") + phone.name)
    }
    FileDialog { id: picker; title: "Send files to your phone"; fileMode: FileDialog.OpenFiles; onAccepted: root.send(selectedFiles.map(u => u)) }

    fullRepresentation: GlassCard {
        id: card
        Layout.minimumWidth: 520; Layout.preferredWidth: 560
        Layout.minimumHeight: 144; Layout.preferredHeight: 160
        Style { id: c }

        readonly property int pad: 16
        readonly property int gap: 10
        readonly property int mr: 20                                   // module corner radius
        readonly property color module: Qt.rgba(1, 1, 1, 0.07)
        readonly property color moduleHover: Qt.rgba(1, 1, 1, 0.11)
        readonly property color light: "#F2F2F5"

        component Tip: QQC2.ToolTip { delay: 600; timeout: 2500 }

        // a glass module
        component Module: Rectangle {
            radius: card.mr
            color: card.module
        }
        // the round bubble at the top of a module: red when connected
        component Bubble: Rectangle {
            property string icon
            property bool on: false
            implicitWidth: 36; implicitHeight: 36
            radius: 18
            color: on ? c.accent : Qt.rgba(1, 1, 1, 0.14)
            Behavior on color { ColorAnimation { duration: 160 } }
            Kirigami.Icon { anchors.centerIn: parent; width: 17; height: 17; isMask: true; color: "white"; source: parent.icon }
        }
        // a module's heading: bubble, name, and a line under the name
        component Head: RowLayout {
            property string icon
            property bool on: false
            property string title
            property string sub
            spacing: 10
            Bubble { icon: parent.icon; on: parent.on }
            ColumnLayout {
                Layout.fillWidth: true; spacing: 0
                Text { text: parent.parent.title; color: c.text; font.pixelSize: 13; font.weight: Font.DemiBold
                       elide: Text.ElideRight; Layout.fillWidth: true; textFormat: Text.PlainText }
                Text { text: parent.parent.sub; color: c.muted; font.pixelSize: 11
                       elide: Text.ElideRight; Layout.fillWidth: true; textFormat: Text.PlainText }
            }
        }
        // an address you can click to copy
        component Address: Text {
            id: ad
            property string value
            text: root.copied && root.copied === value ? "Copied" : value
            color: root.copied === value ? c.accent : (adM.containsMouse ? c.text : c.muted)
            font.family: c.mono; font.pixelSize: 11
            elide: Text.ElideRight
            MouseArea { id: adM; anchors.fill: parent; anchors.margins: -3; hoverEnabled: true; enabled: ad.value.length > 0
                        cursorShape: Qt.PointingHandCursor; onClicked: root.copy(ad.value) }
            Tip { visible: adM.containsMouse && ad.value.length > 0; text: "Copy " + ad.value }
        }
        // a small round action button
        component Action: Rectangle {
            id: ac
            property string icon
            property string tip
            signal hit()
            implicitWidth: 28; implicitHeight: 28
            radius: 14
            color: acM.containsMouse ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.12)
            scale: acM.pressed ? 0.9 : 1
            opacity: enabled ? 1 : 0.35
            Behavior on color { ColorAnimation { duration: 140 } }
            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            Kirigami.Icon { anchors.centerIn: parent; width: 15; height: 15; isMask: true; color: c.text; source: ac.icon }
            MouseArea { id: acM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ac.hit() }
            Tip { visible: acM.containsMouse; text: ac.tip }
        }

        RowLayout {
            anchors { fill: parent; margins: card.pad }
            spacing: card.gap

            // ---- this laptop
            Module {
                Layout.preferredWidth: 138; Layout.fillHeight: true
                ColumnLayout {
                    anchors { fill: parent; margins: 12 }
                    spacing: 0
                    Head {
                        Layout.fillWidth: true
                        icon: !root.online ? "network-offline-symbolic"
                              : Sys.net.kind === "Wi-Fi" ? "network-wireless-symbolic" : "network-wired-symbolic"
                        on: root.online
                        title: "This laptop"
                        sub: !root.online ? "Offline" : Sys.net.login ? "Needs a sign-in" : !Sys.net.online ? "No internet" : Sys.net.kind
                    }
                    Item { Layout.fillHeight: true }
                    Text {
                        visible: root.online && Sys.net.name !== ""
                        text: Sys.net.name
                        color: c.text; font.pixelSize: 12
                        elide: Text.ElideRight; Layout.fillWidth: true; textFormat: Text.PlainText
                    }
                    Address { visible: root.online; value: Sys.net.ip; Layout.fillWidth: true }
                    Text { visible: !root.online; text: "No network"; color: c.muted; font.pixelSize: 12 }
                }
            }

            // ---- phone (KDE Connect); drop files on it to send them
            Module {
                id: phoneMod
                Layout.preferredWidth: 198; Layout.fillHeight: true
                readonly property bool reachable: !!root.phone && root.phone.reachable
                border.width: drop.containsDrag ? 2 : 0
                border.color: reachable ? c.accent : c.subtle
                scale: drop.containsDrag && reachable ? 1.03 : 1
                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                DropArea {
                    id: drop
                    anchors.fill: parent
                    keys: ["text/uri-list"]
                    onDropped: (d) => { if (phoneMod.reachable && d.hasUrls) { root.send(Array.from(d.urls)); d.acceptProposedAction() } }
                }
                Rectangle {   // "drop to send" over the module while something is dragged onto it
                    anchors.fill: parent
                    radius: parent.radius
                    z: 5
                    color: phoneMod.reachable ? c.accent : "#262626"
                    opacity: drop.containsDrag || root.did !== "" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 6
                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 28; Layout.preferredHeight: 28
                            isMask: true; color: phoneMod.reachable ? c.textOnAccent : c.text
                            source: root.did !== "" ? "dialog-ok-apply-symbolic" : phoneMod.reachable ? "document-send-symbolic" : "smartphone-symbolic"
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: root.did !== "" ? root.did : phoneMod.reachable ? "Drop to send" : "Phone not connected"
                            color: phoneMod.reachable ? c.textOnAccent : c.text; font.pixelSize: 12; font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap; Layout.maximumWidth: phoneMod.width - 24
                        }
                    }
                }
                ColumnLayout {
                    anchors { fill: parent; margins: 12 }
                    spacing: 0
                    Head {
                        Layout.fillWidth: true
                        icon: "smartphone-symbolic"
                        on: root.kdcOn || !!root.fl
                        title: root.phone ? root.phone.name : (root.fl ? root.fl.device : "Phone")
                        sub: root.phoneCharging ? "Charging"
                             : root.kdcOn ? "Connected"
                             : root.fl ? "Linked over Tailscale"
                             : !root.phone ? "Not paired" : "Not connected"
                    }
                    Item { Layout.fillHeight: true }
                    // what it's playing and today's screen time, from Frost Link
                    ColumnLayout {
                        visible: !!root.fl
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            visible: !!(root.fl && root.fl.media && root.fl.media.title)
                            Layout.fillWidth: true
                            text: root.fl && root.fl.media ? (root.fl.media.playing ? "♪ " : "❚❚ ") + root.fl.media.title
                                  + (root.fl.media.artist ? "  ·  " + root.fl.media.artist : "") : ""
                            color: c.text; font.pixelSize: 11; elide: Text.ElideRight; textFormat: Text.PlainText
                        }
                        Text {
                            visible: !!(root.fl && root.fl.screentime_today !== null && root.fl.screentime_today !== undefined)
                            text: "Screen time today  " + root.dur(root.fl ? root.fl.screentime_today : 0)
                            color: c.muted; font.pixelSize: 10; font.family: c.mono
                        }
                    }
                    Item { Layout.preferredHeight: 6 }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        // battery capsule
                        Item {
                            readonly property int pct: root.phonePct
                            readonly property bool low: pct >= 0 && pct <= 15 && !root.phoneCharging
                            visible: pct >= 0
                            implicitWidth: 34; implicitHeight: 16
                            Rectangle {
                                id: cap
                                width: 30; height: 16; radius: 5
                                color: "transparent"; border.color: Qt.rgba(1, 1, 1, 0.35); border.width: 1.5
                                Rectangle {
                                    x: 3; y: 3; height: parent.height - 6; radius: 2.5
                                    width: Math.max(2, (parent.width - 6) * parent.parent.pct / 100)
                                    color: parent.parent.low ? c.accent : card.light
                                    Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                                }
                            }
                            Rectangle { x: cap.width + 1; y: 5; width: 2.5; height: 6; radius: 1; color: Qt.rgba(1, 1, 1, 0.35) }
                        }
                        Text {
                            readonly property int pct: root.phonePct
                            visible: pct >= 0
                            text: (root.phoneCharging ? "⚡" : "") + pct + "%"
                            color: pct >= 0 && pct <= 15 && !root.phoneCharging ? c.accent : c.text
                            font.family: c.mono; font.pixelSize: 12
                        }
                        Text {
                            visible: !root.kdcOn && !root.fl
                            text: !root.phone ? "Pair in KDE Connect" : "Open KDE Connect on it"
                            color: c.muted; font.pixelSize: 11
                            elide: Text.ElideRight; Layout.fillWidth: true
                            wrapMode: Text.WordWrap; maximumLineCount: 2
                        }
                        Item { Layout.fillWidth: true; visible: root.kdcOn || !!root.fl }
                        Action { visible: root.kdcOn; icon: "document-send-symbolic"; tip: "Send files"; onHit: picker.open() }
                        Action { visible: root.kdcOn; icon: "edit-paste-symbolic"; tip: "Send what you copied"; onHit: { root.ask("clipboard", "sendClipboard"); root.tell("Clipboard sent") } }
                        Action { visible: root.kdcOn; icon: "audio-volume-high-symbolic"; tip: "Ring it"; onHit: { root.ask("findmyphone", "ring"); root.tell("Ringing…") } }
                    }
                }
            }

            // ---- Tailscale
            Module {
                Layout.fillWidth: true; Layout.fillHeight: true
                ColumnLayout {
                    anchors { fill: parent; margins: 12 }
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Bubble { icon: "network-vpn-symbolic"; on: root.tsOn; opacity: root.ts.state === "none" ? 0.4 : 1
                                 MouseArea { anchors.fill: parent; enabled: root.ts.state !== "none"; cursorShape: Qt.PointingHandCursor; onClicked: Sys.run(root.tsOn ? "tailscale down" : "tailscale up --timeout 20s") } }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 0
                            Text { text: "Tailscale"; color: c.text; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Address { visible: root.tsOn; value: root.ts.self; Layout.fillWidth: true }
                            Text { visible: !root.tsOn; color: c.muted; font.pixelSize: 11
                                   text: ({ none: "Not installed", off: "Off", login: "Needs a sign-in" })[root.ts.state] || "…" }
                        }
                    }
                    Item { Layout.fillHeight: true }
                    Repeater {   // your other devices, online first
                        model: root.tsOn ? root.ts.peers.slice(0, 3) : []
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 18
                            spacing: 7
                            Rectangle { width: 6; height: 6; radius: 3; color: modelData.online ? c.accent : c.subtle }
                            Text { text: modelData.name; color: modelData.online ? c.text : c.muted; font.pixelSize: 12
                                   elide: Text.ElideRight; Layout.fillWidth: true; textFormat: Text.PlainText }
                            Address { visible: modelData.online; value: modelData.ip || "" }
                            Text { visible: !modelData.online; text: root.ago(modelData.seen)
                                   color: c.muted; font.family: c.mono; font.pixelSize: 11 }
                        }
                    }
                    Text {
                        visible: root.tsOn && root.ts.peers.length === 0
                        text: "No other devices"; color: c.muted; font.pixelSize: 11
                    }
                }
            }
        }
    }
}
