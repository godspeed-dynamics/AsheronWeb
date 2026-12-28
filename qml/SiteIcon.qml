import QtQuick
import AsheronWeb.Core

// The icon of a site, or its first letter.
Item {
    id: s
    property url source
    property string name
    property string keep              // the site whose icon is kept for bookmarks and tabs that are not loaded
    property color ink: Theme.fg
    implicitWidth: Theme.px(16); implicitHeight: implicitWidth
    Timer { id: keeper; interval: 300; onTriggered: { const host = s.keep; if (host && img.visible) img.grabToImage(r => r.saveToFile(Core.iconFile(host)), Qt.size(32, 32)) } }
    Image { id: img; onStatusChanged: if (status === Image.Ready && s.keep) keeper.restart(); anchors.fill: parent; source: s.source; sourceSize: Qt.size(32, 32); smooth: true; mipmap: true; visible: status === Image.Ready && implicitWidth > 1 }
    Rectangle {
        anchors.fill: parent; visible: !img.visible; radius: 3; color: "transparent"; border.color: Qt.alpha(s.ink, 0.5)
        Words { anchors.centerIn: parent; text: (s.name || "?").charAt(0).toUpperCase(); size: 11; font.weight: Font.DemiBold; color: s.ink }
    }
}
