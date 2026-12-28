import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import AsheronWeb.Core

// Finds an open tab in any window, or one that was closed.
Popup {
    id: p
    required property var win
    property var rows: []
    property int picked: 0
    property var beside: null           // choosing a tab to put next to this one
    parent: Overlay.overlay; x: Math.round((parent.width - width) / 2); y: Theme.px(70)
    width: Math.min(Theme.px(620), win.width - 40); padding: 10
    modal: true; focus: true
    Overlay.modal: Rectangle { color: "#70000000" }
    background: PanelBack { border.color: Theme.accent }
    function start(next) { beside = next || null; what.text = ""; refresh(); open(); what.forceActiveFocus() }
    function refresh() {
        const words = what.text.toLowerCase().split(/\s+/).filter(Boolean), fits = r => words.every(w => (r.title + " " + r.sub).toLowerCase().includes(w)), list = []
        for (const w of beside ? [win] : win.app.windows.filter(w => w.isPrivate === win.isPrivate && !w.isApp)) for (let i = 0; i < w.tabs.count; i++) { const t = w.byId(w.tabs.get(i).tid); if (t && t !== beside) list.push({ title: t.title, sub: t.host, icon: t.icon, tab: t, used: t.used }) }
        list.sort((a, b) => b.used - a.used)
        if (!beside && !what.text && list.length > 1 && list[0].tab === win.currentTab) list.push(list.shift())      // the one before is the likely choice
        if (!beside) for (const c of win.closedTabs.slice().reverse()) list.push({ title: c.title || c.url, sub: Core.host(c.url), icon: win.siteIcon(c.url), closed: c })
        if (beside) list.push({ title: "New tab", sub: "", icon: "", fresh: true })
        rows = list.filter(fits).slice(0, 60); picked = 0
    }
    function pick(r) {
        const b = beside; close(); if (!r) return
        if (b) { win.pair(b, r.fresh ? win.newTab("asheron://home", { back: true, at: win.indexOf(b.tid) + 1 }) : r.tab); return }
        if (r.closed) win.reopen(r.closed)
        else { const w = r.tab.win; w.activateId(r.tab.tid); if (w !== win) { w.raise(); w.requestActivate() } }
    }
    onClosed: win.contentFocus()
    contentItem: ColumnLayout {
        spacing: 8
        Words { visible: p.beside !== null; text: "Which tab goes next to this one?"; font.weight: Font.DemiBold; leftPadding: 4 }
        Field { id: what; Layout.fillWidth: true; implicitHeight: Theme.px(36); placeholderText: "Search tabs"; onTextEdited: p.refresh()
            Keys.onPressed: e => { if (e.key === Qt.Key_Down) p.picked = Math.min(p.rows.length - 1, p.picked + 1); else if (e.key === Qt.Key_Up) p.picked = Math.max(0, p.picked - 1); else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) p.pick(p.rows[p.picked]); else return; e.accepted = true; list.positionViewAtIndex(p.picked, ListView.Contain) } }
        Words { visible: !p.rows.length; text: "No tab like this"; color: Theme.dim; leftPadding: 4 }
        ListView {
            id: list
            Layout.fillWidth: true; Layout.preferredHeight: Math.min(contentHeight, Theme.px(430)); clip: true; boundsBehavior: Flickable.StopAtBounds
            model: p.rows
            delegate: Rectangle {
                id: row
                required property int index
                required property var modelData
                readonly property bool lit: index === p.picked
                width: ListView.view.width; height: Theme.px(36); radius: 4; color: lit ? Theme.accent : "transparent"
                SiteIcon { id: icon; x: Theme.px(10); anchors.verticalCenter: parent.verticalCenter; source: row.modelData.icon; name: row.modelData.title; ink: row.lit ? Theme.onAccent : Theme.fg }
                Words { id: t; x: Theme.px(38); height: parent.height; width: Math.min(implicitWidth, parent.width * 0.6); text: row.modelData.title; color: row.lit ? Theme.onAccent : Theme.fg }
                Words { anchors { left: t.right; leftMargin: 12; right: note.left; rightMargin: 8 } height: parent.height; text: row.modelData.sub; color: row.lit ? Theme.onAccent : Theme.dim }
                Words { id: note; anchors { right: parent.right; rightMargin: 10 } height: parent.height; size: 13; elide: Text.ElideNone; text: row.modelData.closed ? "Closed" : ""; color: row.lit ? Theme.onAccent : Theme.dim }
                MouseArea { anchors.fill: parent; hoverEnabled: true; onPositionChanged: p.picked = row.index; onClicked: p.pick(row.modelData) }
            }
        }
    }
}
