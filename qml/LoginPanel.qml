import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

// Under a login field: the saved logins of this site, or a new strong password. The page gets nothing until one is chosen.
Rectangle {
    id: p
    required property var tab
    property var users: []
    property bool fresh: false
    property string origin
    visible: false
    width: Theme.px(290); height: column.implicitHeight + 10; color: "transparent"
    function hear(m) {
        if (m.kind === "leave") { away.restart(); return }
        away.stop()
        const now = m.origin, z = tab.view.zoomFactor
        Vault.users(now, list => {
            if (Core.origin(tab.view.url) !== now) return
            users = list; origin = now; fresh = m.fresh
            x = Math.max(4, Math.min(m.x * z, tab.width - width - 4)); y = Math.min(m.y * z + 4, tab.height - height - 4)
            visible = list.length > 0 || m.fresh
        })
    }
    function fill(user, pass, all) { visible = false; tab.view.forceActiveFocus(); tab.js("asheron.fill(" + [origin, user, pass, all === true].map(v => JSON.stringify(v)).join(",") + ")") }
    Timer { id: away; interval: 180; onTriggered: if (!over.hovered) p.visible = false }
    HoverHandler { id: over; onHoveredChanged: if (!hovered && !p.tab.view.activeFocus) away.restart() }
    PanelBack { anchors.fill: parent; border.color: Theme.accent }
    Column {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 5 }
        component Choice: AbstractButton {
            id: c
            property string glyph
            property string sub
            width: column.width; height: Theme.px(sub ? 44 : 34); focusPolicy: Qt.NoFocus
            background: Rectangle { radius: 4; color: c.down ? Theme.press : c.hovered ? Theme.accent : "transparent" }
            contentItem: Item {
                Glyph { x: 2; height: parent.height; size: 17; text: c.glyph; color: c.hovered ? Theme.onAccent : Theme.dim }
                Words { x: Theme.px(28); width: parent.width - x; y: c.sub ? 2 : 0; height: c.sub ? parent.height / 2 : parent.height; text: c.text; color: c.hovered ? Theme.onAccent : Theme.fg }
                Words { visible: c.sub !== ""; x: Theme.px(28); width: parent.width - x; y: parent.height / 2 - 1; height: parent.height / 2; size: 12; text: c.sub; color: c.hovered ? Theme.onAccent : Theme.dim }
            }
        }
        Choice { visible: p.fresh; glyph: "key"; text: "Use a strong password"; sub: "Saved when you send the form"; onClicked: p.fill("", Vault.strong(), true) }
        Repeater { model: p.users.slice(0, 6); Choice { required property var modelData; glyph: "person"; text: modelData.user || "No user name"; onClicked: Vault.fetch(p.origin, modelData.user, pass => { if (pass) p.fill(modelData.user, pass) }) } }
        Choice { glyph: "settings"; text: "Manage passwords"; onClicked: { p.visible = false; p.tab.win.openInternal("passwords") } }
    }
}
