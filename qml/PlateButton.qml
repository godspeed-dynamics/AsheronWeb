import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

// A button with words. `main` is the one to press.
AbstractButton {
    id: b
    property bool main: false
    implicitWidth: label.implicitWidth + Theme.px(28); implicitHeight: Theme.px(30)
    background: Rectangle {
        radius: 5
        color: b.main ? (b.down ? Qt.darker(Theme.accent, 1.2) : b.hovered ? Qt.lighter(Theme.accent, 1.1) : Theme.accent) : b.down ? Theme.press : b.hovered ? Theme.border : "transparent"
        border.width: b.visualFocus ? 2 : b.main ? 0 : 1; border.color: b.visualFocus ? Theme.fg : Theme.border
    }
    contentItem: Words { id: label; text: b.text; color: b.main ? Theme.onAccent : Theme.fg; font.weight: b.main ? Font.DemiBold : Font.Normal; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideNone }
}
