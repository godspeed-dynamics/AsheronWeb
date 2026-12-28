import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

AbstractButton {
    id: b
    property string glyph
    property int size: 19
    property bool filled: false
    property bool on: false
    property string tip
    property bool quiet: false          // pressed: no tip until the pointer comes back
    onPressed: quiet = true
    onHoveredChanged: if (!hovered) quiet = false
    property color ink: on ? Theme.accent : Theme.fg
    implicitWidth: Theme.px(34); implicitHeight: Theme.px(30)
    focusPolicy: Qt.TabFocus
    opacity: enabled ? 1 : 0.32
    Accessible.name: tip || glyph
    background: Rectangle {
        radius: 5
        color: b.down ? Theme.press : b.hovered ? Theme.border : "transparent"
        border.width: b.visualFocus ? 1 : 0; border.color: Theme.fg
    }
    contentItem: Glyph { text: b.glyph; size: b.size; filled: b.filled; color: b.ink }
    Tip { text: b.tip; shown: b.hovered && !b.quiet && b.tip !== "" }
}
