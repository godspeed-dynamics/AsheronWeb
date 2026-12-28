import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

TextField {
    id: f
    font.family: Theme.font; font.pixelSize: Theme.px(14)
    color: Theme.fg; placeholderTextColor: Theme.dim
    selectionColor: Theme.accent; selectedTextColor: Theme.onAccent
    selectByMouse: true
    implicitHeight: Theme.px(30); padding: 0; leftPadding: 10; rightPadding: 10
    verticalAlignment: TextInput.AlignVCenter
    background: Rectangle { radius: 5; color: Theme.bg; border.color: f.activeFocus ? Theme.accent : Theme.border }
}
