import QtQuick
import AsheronWeb.Core

Text {
    property int size: 14
    font.family: Theme.font
    font.pixelSize: Theme.px(size)
    color: Theme.fg
    textFormat: Text.PlainText
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
}
