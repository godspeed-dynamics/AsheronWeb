import QtQuick
import QtQuick.Layouts
import AsheronWeb.Core

// A small panel at the top right of the page, with a title, words and buttons.
Rectangle {
    id: n
    property string title
    property string text
    default property alias buttons: row.data
    signal closed()
    width: Math.min(Theme.px(400), parent.width - 36); height: column.implicitHeight + 28; color: "transparent"
    PanelBack { anchors.fill: parent; border.color: Theme.accent }
    MouseArea { anchors.fill: parent; hoverEnabled: true }
    ColumnLayout {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 } spacing: 8
        RowLayout {
            spacing: 8
            Words { Layout.fillWidth: true; size: 16; font.weight: Font.DemiBold; text: n.title }
            IconButton { glyph: "close"; tip: "Close"; onClicked: n.closed() }
        }
        Words { visible: text !== ""; Layout.fillWidth: true; color: Theme.dim; wrapMode: Text.Wrap; maximumLineCount: 4; text: n.text }
        RowLayout { id: row; spacing: 8 }
    }
}
