import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import AsheronWeb.Core

Panel {
    id: p
    required property var win
    width: Theme.px(390)
    readonly property var items: win.app.downloads.filter(d => d.isPrivate === win.isPrivate)
    contentItem: ColumnLayout {
        spacing: 8
        RowLayout {
            Words { text: "Downloads"; size: 16; font.weight: Font.DemiBold; Layout.fillWidth: true }
            PlateButton { text: "Open folder"; onClicked: { Core.openFile(Core.downloadFolder()); p.close() } }
        }
        Words { visible: p.items.length === 0; text: "Nothing downloaded since AsheronWeb was started."; color: Theme.dim; Layout.fillWidth: true }
        ListView {
            Layout.fillWidth: true; implicitHeight: Math.min(contentHeight, Theme.px(420)); clip: true; spacing: 2
            model: p.items
            delegate: Rectangle {
                id: row
                required property var modelData
                width: ListView.view.width; height: Theme.px(54); radius: 5; color: over.hovered ? Theme.border : "transparent"
                HoverHandler { id: over }
                TapHandler { enabled: row.modelData.done; onTapped: Core.openFile(row.modelData.path) }
                Glyph { id: g; x: 8; height: parent.height; text: row.modelData.done ? "draft" : row.modelData.running ? "downloading" : "error"; color: row.modelData.running ? Theme.accent : Theme.dim; size: 21 }
                Column {
                    anchors { left: g.right; leftMargin: 10; right: tools.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    Words { width: parent.width; text: row.modelData.name; elide: Text.ElideMiddle }
                    Words { width: parent.width; text: row.modelData.about; size: 13; color: Theme.dim }
                    Rectangle { visible: row.modelData.running; width: parent.width; height: 3; color: Theme.border; Rectangle { height: 3; width: parent.width * row.modelData.part; color: Theme.accent } }
                }
                Row {
                    id: tools
                    anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    IconButton { visible: row.modelData.running; glyph: row.modelData.request.isPaused ? "play_arrow" : "pause"; tip: row.modelData.request.isPaused ? "Resume" : "Pause"; onClicked: row.modelData.request.isPaused ? row.modelData.request.resume() : row.modelData.request.pause() }
                    IconButton { visible: row.modelData.running; glyph: "close"; tip: "Cancel"; onClicked: row.modelData.request.cancel() }
                    IconButton { visible: row.modelData.done; glyph: "folder_open"; tip: "Show in folder"; onClicked: Core.showInFolder(row.modelData.path) }
                    IconButton { visible: !row.modelData.running; glyph: "playlist_remove"; tip: "Remove from this list"; onClicked: p.win.app.removeDownload(row.modelData) }
                }
            }
        }
    }
}
