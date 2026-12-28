import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

// One line of a menu. Lines that are not `shown` take no room.
MenuItem {
    id: i
    property string keys
    property string glyph
    property bool shown: true
    visible: shown
    height: shown ? implicitHeight : 0
    implicitHeight: Theme.px(31)
    implicitWidth: label.implicitWidth + hint.implicitWidth + Theme.px(72)
    padding: 0
    indicator: null
    arrow: Glyph { visible: i.subMenu !== null; text: "chevron_right"; size: 17; x: i.width - width - 8; height: i.height; color: label.color }
    background: Rectangle { radius: 4; color: i.highlighted && i.enabled ? Theme.accent : "transparent" }
    contentItem: Item {
        Glyph { x: Theme.px(8); height: parent.height; size: 17; text: i.checkable ? (i.checked ? "check" : "") : i.glyph; color: label.color }
        Words { id: label; x: Theme.px(34); width: parent.width - x - hint.width - Theme.px(16); height: parent.height; text: i.text
            color: !i.enabled ? Qt.alpha(Theme.dim, 0.45) : i.highlighted ? Theme.onAccent : Theme.fg }
        Words { id: hint; anchors.right: parent.right; anchors.rightMargin: Theme.px(10); height: parent.height; text: i.keys; size: 13; color: i.highlighted && i.enabled ? Theme.onAccent : Theme.dim }
    }
}
