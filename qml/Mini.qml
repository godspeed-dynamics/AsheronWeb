import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

// The small window: the page of one tab, showing its film alone, over the other windows.
Window {
    id: mini
    required property var app
    property var tab: null
    property bool paused: false
    property real part: 0
    title: "Picture in picture"; color: "black"
    flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    minimumWidth: 220; minimumHeight: 124

    function take(t) {
        if (tab) give()
        t.js("asheron.mini(true)", r => {
            const f = r ? JSON.parse(r) : null
            if (!f) { t.win.say("There is no video on this page"); return }
            const w = Math.round(Math.min(480, 380 * f.w / f.h)), h = Math.round(w * f.h / f.w)
            width = w; height = h;
            x = Screen.virtualX + Screen.width - w - 24; y = Screen.virtualY + Screen.height - h - 70
            paused = f.paused; controls.film = !f.frame
            tab = t; t.mini = true
            t.lend(contentItem)
            Core.floatMini(); show()
        })
    }
    // back: also show the tab; otherwise the film stops, as nobody can see it
    function give(back, keep) {
        const t = tab; if (!t) return
        tab = null; hide()
        if (!back && !keep) t.js("asheron.control('pause')")
        t.js("asheron.mini(false)")
        t.lend(null); t.mini = false
        if (back) { t.win.activateId(t.tid); t.win.raise(); t.win.requestActivate() }
    }
    function control(what) { tab.js("asheron.control(" + JSON.stringify(what) + ")", r => { const s = r ? JSON.parse(r) : null; if (s) { paused = s.paused; part = s.part } }) }
    onClosing: give()
    Timer { interval: 1000; repeat: true; running: mini.visible && over.hovered && controls.film; triggeredOnStart: true; onTriggered: mini.control(null) }

    Item {
        z: 10; anchors.fill: parent
        HoverHandler { id: over }
        MouseArea { anchors.fill: parent; onPressed: mini.startSystemMove(); onDoubleClicked: mini.give(true); onWheel: e => e.accepted = true }
        Rectangle {
            id: controls
            property bool film: true
            anchors.fill: parent; color: "#90000000"; opacity: over.hovered ? 1 : 0; visible: opacity > 0
            Behavior on opacity { enabled: !Theme.calm; NumberAnimation { duration: 120 } }
            Row {
                anchors.centerIn: parent; spacing: 10; visible: controls.film
                IconButton { ink: "white"; size: 24; implicitWidth: 40; implicitHeight: 40; glyph: "replay_10"; tip: "Back 10 seconds"; onClicked: mini.control(-10) }
                IconButton { ink: "white"; size: 34; implicitWidth: 48; implicitHeight: 40; filled: true; glyph: mini.paused ? "play_arrow" : "pause"; tip: mini.paused ? "Play" : "Pause"; onClicked: mini.control("play") }
                IconButton { ink: "white"; size: 24; implicitWidth: 40; implicitHeight: 40; glyph: "forward_10"; tip: "On 10 seconds"; onClicked: mini.control(10) }
            }
            IconButton { ink: "white"; x: 6; y: 6; glyph: "tab"; tip: "Back to the tab"; onClicked: mini.give(true) }
            IconButton { ink: "white"; anchors.right: parent.right; anchors.rightMargin: 6; y: 6; glyph: "close"; tip: "Close"; onClicked: mini.give() }
            Rectangle { anchors.bottom: parent.bottom; height: 3; width: parent.width * mini.part; color: Theme.accent; visible: controls.film }
        }
        MouseArea { anchors { right: parent.right; bottom: parent.bottom } width: 18; height: 18; cursorShape: Qt.SizeFDiagCursor; onPressed: mini.startSystemResize(Qt.RightEdge | Qt.BottomEdge) }
    }
}
