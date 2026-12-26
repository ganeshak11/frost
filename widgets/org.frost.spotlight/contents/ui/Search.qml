// Plasma's search (the runners KRunner uses), handed on as a plain finished list.
// While someone types, its model adds, moves and removes rows many times a second; Qt's ListView
// loses count of rows of different heights then and leaves old ones standing under the new.
// So nothing shows the model itself: at most once a frame `rows` is written anew, if it says something else.
import QtQuick
import org.kde.milou as Milou

QtObject {
    id: s
    property alias query: results.queryString
    readonly property alias querying: results.querying
    /// [{ title, sub, group, icon, target, actions, first }]; first: the first of its group
    property var rows: []
    signal asked(string text, int cursor)      // a result wants something else to be typed

    property string seen: ""
    function soon() { if (!settle.running) settle.start() }
    function take() {
        const out = []
        for (let i = 0; i < raw.count; i++) {
            const m = raw.objectAt(i)?.model
            if (m) out.push({ title: m.display || "", sub: m.subtext || "", group: m.category || "", icon: m.decoration, target: m.urls && m.urls.length ? m.urls[0].toString() : "",
                              actions: (m.actions || []).map(a => a.text || "").filter(t => t), first: !out.length || out[out.length - 1].group !== (m.category || "") })
        }
        const now = JSON.stringify(out.map(r => [r.title, r.sub, r.group, r.actions]))
        if (now !== seen) { seen = now; rows = out }
    }
    /// Run a row (or its first action). It is looked up again: the model may have moved on since. True: done, close.
    function run(row, action) {
        for (let i = 0; row && i < raw.count; i++) {
            const m = raw.objectAt(i)?.model
            if (!m || (m.display || "") !== row.title || (m.subtext || "") !== row.sub || (m.category || "") !== row.group) continue
            const at = results.index(i, 0)
            return action ? results.runAction(at, 0) : results.run(at)
        }
        return false
    }

    property Milou.ResultsModel results: Milou.ResultsModel { id: results; limit: 24; onQueryStringChangeRequested: (q, pos) => s.asked(q, pos) }
    property Timer settle: Timer { id: settle; interval: 16; onTriggered: s.take() }
    property Instantiator raw: Instantiator {
        id: raw; model: results
        delegate: QtObject {
            required property int index
            required property var model
            readonly property string looks: (model.display || "") + "\n" + (model.subtext || "")
            onLooksChanged: s.soon()
        }
        onObjectAdded: s.soon()
        onObjectRemoved: s.soon()
    }
    property Connections moves: Connections {
        target: results
        function onRowsMoved() { s.soon() }
        function onLayoutChanged() { s.soon() }
        function onModelReset() { s.soon() }
    }
}
