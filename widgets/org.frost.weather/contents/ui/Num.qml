import QtQuick.Controls as QQC2
// a number typed as text; the text follows when the number is set from outside
QQC2.TextField {
    property real value
    onValueChanged: if (parseFloat(text) !== value) text = String(value)
    onTextEdited: { const n = parseFloat(text); if (!isNaN(n)) value = n }
}
