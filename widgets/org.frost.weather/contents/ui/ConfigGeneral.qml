import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page
    property alias cfg_city: city.text
    property alias cfg_latitude: latitude.value
    property alias cfg_longitude: longitude.value
    property alias cfg_rainAlerts: rain.checked
    property var found: []
    property string note: ""
    function find() {                       // by name, from Open-Meteo's free place search
        const t = search.text.trim(); if (!t) return
        note = "Looking…"; found = []
        const xhr = new XMLHttpRequest()
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            try { page.found = JSON.parse(xhr.responseText).results || []; page.note = page.found.length ? "" : "No place called that" } catch (e) { page.note = "Couldn't reach the place search" }
        }
        xhr.open("GET", "https://geocoding-api.open-meteo.com/v1/search?count=6&name=" + encodeURIComponent(t)); xhr.send()
    }
    Kirigami.FormLayout {
        RowLayout {
            Kirigami.FormData.label: "Find a place:"
            QQC2.TextField { id: search; placeholderText: "a town or city"; onAccepted: page.find(); Keys.onReturnPressed: (e) => { page.find(); e.accepted = true } }
            QQC2.Button { text: "Find"; onClicked: page.find() }
        }
        ColumnLayout {
            visible: page.found.length > 0
            Repeater {
                model: page.found
                QQC2.Button {
                    text: [modelData.name, modelData.admin1, modelData.country].filter(x => x).join(", ")
                    onClicked: { const t = text; city.text = modelData.name; latitude.value = modelData.latitude; longitude.value = modelData.longitude; page.found = []; page.note = "Set to " + t }
                }
            }
        }
        QQC2.Label { visible: page.note !== ""; text: page.note }
        Kirigami.Separator { Kirigami.FormData.isSection: true }
        QQC2.TextField { id: city; Kirigami.FormData.label: "Name on the card:" }
        Num { id: latitude; Kirigami.FormData.label: "Latitude:" }
        Num { id: longitude; Kirigami.FormData.label: "Longitude:" }
        QQC2.CheckBox { id: rain; text: "Tell me when rain is coming within the hour" }
    }
}
