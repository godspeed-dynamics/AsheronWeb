import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

ToolTip {
    id: t
    property bool shown: false
    visible: shown
    delay: 600
    y: parent ? parent.height + 6 : 0
    padding: 6; leftPadding: 10; rightPadding: 10
    font.family: Theme.font; font.pixelSize: Theme.px(13)
    contentItem: Text { text: t.text; font: t.font; color: Theme.fg; textFormat: Text.PlainText; wrapMode: Text.Wrap }
    background: Rectangle { color: Theme.raised; border.color: Theme.border; radius: 5 }
}
