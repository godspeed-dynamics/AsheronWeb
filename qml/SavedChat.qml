import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

// A line in the list of saved chats: opens it, or deletes it.
AbstractButton {
    id: b
    required property var chat
    required property var panel
    implicitHeight: Theme.px(34); leftPadding: Theme.px(8); rightPadding: Theme.px(4)
    text: chat.title
    onClicked: panel.open(chat.id)
    background: Rectangle { radius: 5; color: b.down ? Theme.press : b.hovered || bin.hovered ? Theme.border : "transparent"; border.width: b.visualFocus ? 1 : 0; border.color: Theme.fg }
    contentItem: Item {
        Words { anchors { left: parent.left; right: date.left; rightMargin: 10 } height: parent.height; text: b.text; font.weight: b.chat.id === b.panel.chat ? Font.DemiBold : Font.Normal }
        Words { id: date; anchors { right: bin.left; rightMargin: 4 } height: parent.height; text: b.panel.when(b.chat.changed); size: 13; color: Theme.dim; elide: Text.ElideNone }
        IconButton { id: bin; anchors { right: parent.right; verticalCenter: parent.verticalCenter } implicitWidth: Theme.px(28); implicitHeight: Theme.px(26); size: 16; ink: Theme.dim; glyph: "delete"; tip: "Delete this chat"; onClicked: b.panel.remove(b.chat.id) }
    }
}
