import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

Item {
    id: bar
    required property var win
    implicitHeight: Theme.px(30)
    readonly property int fits: { let x = 6; const l = Store.bookmarks; for (let i = 0; i < rep.count; i++) { const it = rep.itemAt(i); if (!it) continue; x += it.implicitWidth + 2; if (x > width - Theme.px(36)) return i } return l.length }
    Row {
        x: 6; spacing: 2; height: parent.height
        Repeater {
            id: rep
            model: Store.bookmarks
            AbstractButton {
                id: b
                required property int index
                required property var modelData
                implicitWidth: Math.min(Theme.px(170), t.implicitWidth + Theme.px(38)); width: implicitWidth
                height: Theme.px(26); anchors.verticalCenter: parent.verticalCenter
                opacity: index < bar.fits ? 1 : 0; enabled: opacity > 0
                background: Rectangle { radius: 4; color: b.down ? Theme.press : b.hovered ? Theme.border : "transparent" }
                contentItem: Item {
                    SiteIcon { id: icon; x: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; source: win.siteIcon(b.modelData.url); name: b.modelData.title; ink: Theme.dim }
                    Words { id: t; anchors { left: icon.right; leftMargin: 7; right: parent.right; rightMargin: 7 } height: parent.height; text: b.modelData.title; size: 13 }
                }
                onClicked: win.currentTab.go(modelData.url)
                TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: win.newTab(b.modelData.url, { back: true }) }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { menu.link = b.modelData; menu.popup() } }
                Tip { shown: b.hovered; text: b.modelData.title + "\n" + b.modelData.url }
            }
        }
    }
    Words { visible: Store.bookmarks.length === 0; x: 14; height: parent.height; size: 13; color: Theme.dim; text: "Bookmarks appear here. Press Ctrl+D on a page to add it." }
    IconButton {
        visible: bar.fits < Store.bookmarks.length; anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter } height: Theme.px(26); glyph: "keyboard_double_arrow_right"; size: 17; tip: "More bookmarks"
        onClicked: more.popup(this, 0, height + 2)
    }
    Menu2 {
        id: more
        Instantiator {
            model: Store.bookmarks.slice(bar.fits)
            delegate: Row2 { required property var modelData; text: modelData.title; onTriggered: win.currentTab.go(modelData.url) }
            onObjectAdded: (i, o) => more.insertItem(i, o)
            onObjectRemoved: (i, o) => more.removeItem(o)
        }
    }
    Menu2 {
        id: menu
        property var link: ({})
        Row2 { text: "Open in new tab"; glyph: "tab"; onTriggered: win.newTab(menu.link.url, { back: true }) }
        Row2 { text: "Open in new window"; glyph: "open_in_new"; onTriggered: win.app.openWindow(win.isPrivate, [{ url: menu.link.url }]) }
        Row2 { text: "Open in private window"; glyph: "visibility_off"; onTriggered: win.app.open(true, [menu.link.url]) }
        Line2 {}
        Row2 { text: "Copy address"; glyph: "link"; onTriggered: Core.copy(menu.link.url) }
        Row2 { text: "Edit"; glyph: "edit"; onTriggered: win.editBookmark(menu.link.url, menu.link.title) }
        Row2 { text: "Remove"; glyph: "delete"; onTriggered: Store.removeBookmark(menu.link.url) }
        Line2 {}
        Row2 { text: "All bookmarks"; onTriggered: win.newTab("asheron://bookmarks") }
    }
}
