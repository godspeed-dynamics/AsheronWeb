import QtQuick
import AsheronWeb.Core

Text {
    property int size: 19
    property bool filled: false
    font.family: Theme.icons
    font.pixelSize: Theme.px(size)
    font.variableAxes: ({ FILL: filled ? 1 : 0, wght: 400, opsz: 20 })
    color: Theme.fg
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
}
