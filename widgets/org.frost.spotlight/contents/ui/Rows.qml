// A short list of rows, one under the other in a plain column: whatever their heights do, they
// can't overlap. `items` is a finished array; `row` draws one (it gets index and modelData).
import QtQuick

Flickable {
    id: f
    property var items: []
    property Component row
    property int currentIndex: 0
    readonly property int count: items.length
    readonly property var current: items[currentIndex] ?? null
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentHeight: column.implicitHeight
    onCurrentIndexChanged: Qt.callLater(show)
    function show() {                       // the chosen row, with the line above its group
        const it = rows.itemAt(currentIndex)
        if (!it) return
        if (it.y < contentY) contentY = it.y
        else if (it.y + it.height > contentY + height) contentY = Math.max(0, it.y + it.height - height)
    }
    Column {
        id: column
        width: f.width
        Repeater { id: rows; model: f.items; delegate: f.row }
    }
}
