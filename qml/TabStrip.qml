import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import AsheronWeb.Core

// Slanted plates like the taskbar's, the one in front in the accent colour.
Item {
    id: strip
    required property var win
    readonly property int slant: Theme.px(10)
    readonly property int small: Theme.px(46)
    readonly property color frontFill: win.isPrivate ? Theme.fg : Theme.accent
    readonly property color frontInk: win.isPrivate ? Theme.bg : Theme.onAccent
    implicitHeight: Theme.px(36)

    readonly property int pinnedCount: { let n = 0; for (let i = 0; i < win.tabs.count; i++) if (win.tabs.get(i).pinned) n++; return n }
    readonly property real room: width - Theme.px(50) - pinnedCount * (small - slant)
    readonly property real each: Math.max(Theme.px(76), Math.min(Theme.px(236), room / Math.max(1, win.tabs.count - pinnedCount) + slant))

    ListView {
        id: list
        x: 4; height: parent.height
        width: Math.min(contentWidth + 1, strip.width - Theme.px(46))
        orientation: ListView.Horizontal
        spacing: -strip.slant
        interactive: false
        clip: true
        model: win.tabs
        currentIndex: win.currentIndex
        cacheBuffer: 100000
        highlightMoveDuration: 0
        displaced: Transition { enabled: !Theme.calm; NumberAnimation { properties: "x"; duration: 110; easing.type: Easing.OutQuad } }
        WheelHandler { onWheel: e => list.contentX = Math.max(0, Math.min(list.contentWidth - list.width, list.contentX - (e.angleDelta.y || e.angleDelta.x))) }
        delegate: Item {
            id: cell
            required property int index
            required property int tid
            required property bool pinned
            readonly property var tab: win.byId(tid)
            readonly property bool front: win.currentTab === tab
            readonly property color ink: front ? strip.frontInk : mouse.containsMouse ? Theme.fg : Theme.dim
            width: pinned ? strip.small : strip.each
            height: list.height
            z: front ? 2 : mouse.containsMouse ? 1 : 0
            Accessible.role: Accessible.PageTab; Accessible.name: tab ? tab.title : ""

            Item {
                id: body
                width: parent.width; height: parent.height
                transform: Translate { x: mouse.dragX }
                Shape {
                    anchors.fill: parent; anchors.topMargin: 4
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeWidth: -1
                        fillColor: cell.front ? strip.frontFill : mouse.containsMouse ? Theme.press : Theme.panel
                        startX: strip.slant; startY: 0
                        PathLine { x: body.width; y: 0 }
                        PathLine { x: body.width - strip.slant; y: body.height - 4 }
                        PathLine { x: 0; y: body.height - 4 }
                        PathLine { x: strip.slant; y: 0 }
                    }
                }
                Rectangle { visible: cell.tab !== null && cell.tab.beside; x: strip.slant * 0.2; anchors.bottom: parent.bottom; width: parent.width - strip.slant; height: 3; color: strip.frontFill }      // next to the one in front
                Item {
                    anchors.fill: parent; anchors.topMargin: 4; anchors.leftMargin: strip.slant + Theme.px(6); anchors.rightMargin: strip.slant + 2
                    SiteIcon {
                        id: icon
                        anchors.verticalCenter: parent.verticalCenter; x: cell.pinned ? (parent.width - width) / 2 : 0
                        visible: !(cell.tab && cell.tab.loading)
                        source: cell.tab ? cell.tab.icon : ""; name: cell.tab ? cell.tab.title : ""; ink: cell.ink
                        keep: cell.tab && !win.isPrivate && !cell.tab.wanted && cell.tab.icon ? cell.tab.host : ""
                    }
                    Glyph {
                        anchors.fill: icon; visible: !icon.visible; text: "progress_activity"; size: 16; color: cell.ink
                        RotationAnimation on rotation { running: cell.tab !== null && cell.tab.loading && !Theme.calm; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
                    }
                    Words {
                        visible: !cell.pinned
                        anchors { left: icon.right; leftMargin: 8; right: sound.visible ? sound.left : shut.visible ? shut.left : parent.right; rightMargin: 2; top: parent.top; bottom: parent.bottom }
                        text: cell.tab ? cell.tab.title : ""; color: cell.ink; font.weight: cell.front ? Font.DemiBold : Font.Normal
                    }
                    IconButton {
                        id: sound
                        visible: cell.tab !== null && (cell.tab.audible || cell.tab.muted) && !cell.pinned
                        anchors { right: shut.visible ? shut.left : parent.right; verticalCenter: parent.verticalCenter }
                        width: Theme.px(22); height: width; size: 15; ink: cell.ink; glyph: cell.tab && cell.tab.muted ? "volume_off" : "volume_up"
                        tip: cell.tab && cell.tab.muted ? "Unmute" : "Mute"
                        onClicked: cell.tab.view.audioMuted = !cell.tab.view.audioMuted
                    }
                    IconButton {
                        id: shut
                        visible: !cell.pinned && (cell.front || strip.each > Theme.px(110))
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: Theme.px(22); height: width; size: 15; ink: cell.ink; glyph: "close"; tip: "Close tab"
                        background: Rectangle { radius: 4; color: Qt.alpha(cell.ink, shut.down ? 0.35 : shut.hovered ? 0.2 : 0) }
                        onClicked: win.closeTab(cell.tid)
                    }
                }
            }
            MouseArea {
                id: mouse
                property real grab: 0
                property real dragX: 0
                property bool moved: false
                anchors.fill: parent; z: -1
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                onPressed: e => { if (e.button === Qt.LeftButton) { win.activateId(cell.tid); grab = e.x; moved = false } }
                onPositionChanged: e => {
                    if (!(pressedButtons & Qt.LeftButton)) return
                    const by = e.x - grab
                    if (!moved && Math.abs(by) < 8) return
                    moved = true
                    const step = cell.width - strip.slant
                    // Pinned tabs stay among themselves at the front.
                    const lo = cell.pinned ? 0 : strip.pinnedCount, hi = (cell.pinned ? strip.pinnedCount : win.tabs.count) - 1
                    const to = Math.max(lo, Math.min(hi, cell.index + Math.round(by / step)))
                    if (to !== cell.index) { dragX = by - (to - cell.index) * step; win.moveTab(cell.index, to) }
                    else dragX = by
                }
                onReleased: { dragX = 0; moved = false }
                onCanceled: { dragX = 0; moved = false }
                onClicked: e => { if (e.button === Qt.MiddleButton) win.closeTab(cell.tid); else if (e.button === Qt.RightButton) { menu.tid = cell.tid; menu.popup() } }
            }
            Tip { shown: mouse.containsMouse && !mouse.pressed; delay: 900; text: cell.tab ? cell.tab.title + (cell.tab.host ? "\n" + cell.tab.host : "") + (cell.tab.sleeping ? "\nAsleep to save memory" : "") : "" }
        }
    }
    IconButton { x: list.x + list.width + 2; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 2; glyph: "add"; tip: "New tab (Ctrl+T)"; onClicked: win.newTab() }

    Menu2 {
        id: menu
        property int tid: -1
        readonly property var tab: win.byId(tid)
        readonly property int at: win.indexOf(tid)
        Row2 { text: "New tab to the right"; glyph: "add"; onTriggered: win.newTab(undefined, { at: menu.at + 1 }) }
        Line2 {}
        Row2 { text: "Reload"; glyph: "refresh"; onTriggered: menu.tab.reload() }
        Row2 { text: "Duplicate"; glyph: "content_copy"; onTriggered: win.newTab(menu.tab.address, { at: menu.at + 1 }) }
        Row2 { shown: menu.tab !== null && (menu.tab.partner !== null || menu.tab !== win.currentTab); text: menu.tab && menu.tab.partner ? "Stop side by side" : "Show next to the current tab"; glyph: "splitscreen_right"; onTriggered: menu.tab.partner ? win.unpair(menu.tab) : win.pair(win.currentTab, menu.tab) }
        Row2 { text: menu.tab && menu.tab.pinned ? "Unpin" : "Pin"; glyph: "keep"; onTriggered: win.pin(menu.tid, !menu.tab.pinned) }
        Row2 { text: menu.tab && menu.tab.muted ? "Unmute" : "Mute"; glyph: "volume_off"; onTriggered: menu.tab.view.audioMuted = !menu.tab.view.audioMuted }
        Line2 {}
        Row2 { text: "Close"; glyph: "close"; keys: "Ctrl+W"; onTriggered: win.closeTab(menu.tid) }
        Row2 { text: "Close other tabs"; enabled: win.tabs.count > 1; onTriggered: win.closeMany(menu.tid, "others") }
        Row2 { text: "Close tabs to the right"; enabled: menu.at < win.tabs.count - 1; onTriggered: win.closeMany(menu.tid, "right") }
        Row2 { text: "Reopen closed tab"; keys: "Ctrl+Shift+T"; enabled: win.closedTabs.length > 0; onTriggered: win.reopen() }
    }
}
