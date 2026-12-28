import QtQuick
import QtQuick.Controls.Basic
import AsheronWeb.Core

// Address and search in one field.
FocusScope {
    id: box
    required property var win
    readonly property var tab: win.currentTab
    readonly property bool typing: input.activeFocus
    readonly property string address: tab ? (tab.internal === "home" ? "" : tab.searched ? tab.searched : String(tab.address)) : ""
    property string asked            // what was typed, without what was filled in
    property var found: []           // suggestions from the search engine
    property var rows: []
    property int picked: -1
    implicitHeight: Theme.px(32)

    function start(text) { input.forceActiveFocus(Qt.ShortcutFocusReason); if (text !== undefined) { input.text = text; asked = text; input.cursorPosition = text.length } else input.selectAll() }
    function reset() { input.text = Qt.binding(() => box.address); rows = []; found = []; picked = -1; asked = "" }
    onTabChanged: reset()
    onTypingChanged: if (!typing) reset()

    function pretty(u) { return String(u).replace(/^https?:\/\/(www\.)?/, "").replace(/\/$/, "") }
    function refresh() {
        const text = asked.trim(); picked = -1
        if (!text) { rows = []; return }
        const list = [], target = Core.resolve(text), search = String(Core.searchUrl(text)) === String(target)
        list.push(search ? { glyph: "search", title: text, sub: Core.searchName(), url: target } : { glyph: "language", title: text, sub: "Open this address", url: target })
        const fill = input.text.length > asked.length && input.text.startsWith(asked) ? input.text : ""
        if (fill) list.unshift({ glyph: "language", title: fill, sub: "Open this address", url: Core.resolve(fill) })
        if (!win.isPrivate) for (const t of found) if (t !== text) list.push({ glyph: "search", title: t, sub: "", url: Core.searchUrl(t) })
        for (const l of Store.suggest(text, 6)) if (list.length < 9) list.push({ glyph: Store.isBookmarked(l.url) ? "star" : "history", title: l.title || pretty(l.url), sub: pretty(l.url), url: l.url })
        if (search && Core.settings.claude) list.splice(Math.min(1, list.length), 0, { glyph: "chat", title: text, sub: "Ask Claude", url: "", ask: true })
        rows = list
    }
    function pick(row, newTab) { if (row.ask) { const t = row.title; win.contentFocus(); win.askClaude(t, "") } else go(row.url, newTab) }
    function go(where, newTab) { const u = where; win.contentFocus(); if (newTab) win.newTab(u, { front: true }); else tab.go(u) }
    Connections { target: Core; function onSuggestions(text, list) { if (text === box.asked.trim() && box.typing) { box.found = list; const p = box.picked; box.refresh(); box.picked = p } } }

    Rectangle { anchors.fill: parent; radius: 6; color: Theme.bg; border.color: box.typing ? Theme.accent : hover.hovered ? Theme.press : Theme.border }
    HoverHandler { id: hover; cursorShape: Qt.IBeamCursor }

    IconButton {
        id: site
        x: 2; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(30); height: Theme.px(26); size: 16
        readonly property bool insecure: box.tab && box.tab.insecure
        glyph: box.typing || !box.tab || !box.address ? "search" : insecure ? "warning" : box.tab.searched ? "search" : box.tab.internal ? "settings" : box.tab.secure ? "lock" : "description"
        ink: insecure ? Theme.accent : Theme.dim
        tip: "About this site"
        enabled: !box.typing && box.address !== ""; opacity: 1
        onClicked: sitePanel.open()
        SitePanel { id: sitePanel; win: box.win; y: parent.height + 6 }
    }
    TextField {
        id: input
        anchors { left: site.right; right: extras.left; top: parent.top; bottom: parent.bottom }
        focus: true
        padding: 0; leftPadding: 4; background: null
        font.family: Theme.font; font.pixelSize: Theme.px(15)
        color: box.typing ? Theme.fg : "transparent"
        placeholderText: box.typing || !box.address ? "Search with " + Core.searchName() + " or type an address" : ""
        placeholderTextColor: Theme.dim
        selectionColor: Theme.accent; selectedTextColor: Theme.onAccent
        verticalAlignment: TextInput.AlignVCenter
        selectByMouse: true
        inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText
        text: box.address
        property bool selectOnRelease: false
        property bool deleting: false
        onPressed: e => { selectOnRelease = !activeFocus; if (e.button === Qt.RightButton) { if (!activeFocus) { forceActiveFocus(); selectAll() } editMenu.popup() } }
        onReleased: { if (selectOnRelease && selectedText === "") selectAll(); selectOnRelease = false }
        onTextEdited: {
            box.asked = text; box.found = []
            if (!deleting && cursorPosition === text.length && !win.isPrivate) {
                const rest = Store.complete(text)
                if (rest) { const n = text.length; insert(n, rest); select(text.length, n) }
            }
            deleting = false
            box.refresh()
            if (!win.isPrivate) wait.restart()
        }
        Timer { id: wait; interval: 160; onTriggered: Core.fetchSuggestions(box.asked.trim()) }
        function move(by) {
            if (!box.rows.length) { box.asked = text; box.refresh(); return }
            if (box.picked < 0 && by > 0) box.picked = 0        // the first line is lit already
            box.picked = (box.picked + by + box.rows.length + (box.picked < 0 && by < 0 ? 1 : 0)) % box.rows.length
            const r = box.rows[box.picked]; text = r.glyph === "search" || r.ask ? r.title : String(r.url); cursorPosition = text.length
        }
        Keys.onPressed: e => {
            deleting = e.key === Qt.Key_Backspace || e.key === Qt.Key_Delete
            if (e.key === Qt.Key_Down) move(1)
            else if (e.key === Qt.Key_Up) move(-1)
            else if (e.key === Qt.Key_Escape) { if (box.rows.length) { box.reset(); selectAll() } else win.contentFocus() }
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                if (!text.trim()) return
                if (box.picked >= 0) { box.pick(box.rows[box.picked], e.modifiers & Qt.AltModifier); e.accepted = true; return }
                const ctrl = e.modifiers & Qt.ControlModifier
                const where = ctrl && /^[\w-]+$/.test(box.asked) ? Core.resolve(box.asked + ".com") : Core.resolve(text)
                box.go(where, e.modifiers & Qt.AltModifier)
            } else return
            e.accepted = true
        }
        Menu2 {
            id: editMenu
            Row2 { text: "Cut"; keys: "Ctrl+X"; enabled: input.selectedText !== ""; onTriggered: input.cut() }
            Row2 { text: "Copy"; keys: "Ctrl+C"; enabled: input.selectedText !== ""; onTriggered: input.copy() }
            Row2 { text: "Paste"; keys: "Ctrl+V"; enabled: input.canPaste; onTriggered: { input.forceActiveFocus(); input.paste(); box.asked = input.text; box.refresh() } }
            Row2 { text: "Paste and go"; enabled: input.canPaste; onTriggered: { input.selectAll(); input.paste(); box.go(Core.resolve(input.text)) } }
            Row2 { text: "Select all"; keys: "Ctrl+A"; onTriggered: { input.forceActiveFocus(); input.selectAll() } }
        }
    }
    Row {       // when not typing: the site stands out, the rest steps back
        visible: !box.typing && box.address !== ""
        anchors { left: input.left; right: input.right; leftMargin: 4 } height: parent.height; clip: true
        readonly property var parts: { const m = /^(https:\/\/|http:\/\/)?((?:www\.)?)([^\/?#]*)(.*)$/.exec(box.address); return m || ["", "", "", box.address, ""] }
        Words { height: parent.height; size: 15; elide: Text.ElideNone; text: parent.parts[1] === "http://" ? "http://" : ""; color: Theme.accent }
        Words { height: parent.height; size: 15; elide: Text.ElideNone; text: parent.parts[3] }
        Words { height: parent.height; size: 15; elide: Text.ElideNone; text: { let t = parent.parts[4]; try { t = decodeURI(t) } catch (e) {} return t === "/" ? "" : t.replace(/[\u0000-\u0020\u00a0\u2000-\u200f\u2028-\u202f\u205f-\u206f\u3000\ufeff]/g, c => encodeURIComponent(c)) } color: Theme.dim }
    }
    Row {
        id: extras
        anchors { right: parent.right; rightMargin: 2; verticalCenter: parent.verticalCenter }
        IconButton { visible: box.tab !== null && Math.abs(box.tab.view.zoomFactor - 1) > 0.01; width: zoomText.implicitWidth + 14; height: Theme.px(26); tip: "Reset zoom"; onClicked: box.tab.zoom(1)
            contentItem: Words { id: zoomText; text: box.tab ? Math.round(box.tab.view.zoomFactor * 100) + "%" : ""; size: 13; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideNone } }
        IconButton { visible: box.tab !== null && box.tab.web && Core.settings.claude && !box.tab.translation && Core.foreign(box.tab.language); width: Theme.px(30); height: Theme.px(26); size: 17; glyph: "translate"; tip: "Translate to " + Core.settings.translateTo + ", with Claude"; onClicked: box.tab.translate() }
        IconButton { visible: box.tab !== null && (box.tab.readable || box.tab.reading); width: Theme.px(30); height: Theme.px(26); size: 17; glyph: "article"; on: box.tab !== null && box.tab.reading; tip: on ? "Close reader (F9)" : "Reader (F9)"; onClicked: box.tab.reader() }
        IconButton { visible: box.tab !== null && box.tab.popups.length > 0; width: Theme.px(30); height: Theme.px(26); size: 17; glyph: "web_asset_off"; on: true; tip: "Pop-ups blocked"; onClicked: box.tab.popupNote = !box.tab.popupNote }
        IconButton {
            readonly property bool active: box.tab !== null && box.tab.shielded
            visible: box.tab !== null && box.tab.web && Core.settings.shield
            width: Theme.px(count.text ? 44 : 30); height: Theme.px(26)
            tip: active ? (box.tab.blocked ? box.tab.blocked + " ads and trackers blocked" : "Nothing blocked on this page") : "Ad blocking is off for this site"
            onClicked: sitePanel.open()
            contentItem: Item {
                Row { anchors.centerIn: parent; spacing: 3
                    Glyph { text: parent.parent.parent.active ? "shield" : "remove_moderator"; size: 16; color: Theme.dim }
                    Words { id: count; anchors.verticalCenter: parent.verticalCenter; size: 12; color: Theme.dim; text: box.tab && box.tab.shielded && box.tab.blocked ? Math.min(999, box.tab.blocked) : ""; visible: text !== "" } }
            }
        }
        IconButton { visible: box.tab !== null && box.tab.web; width: Theme.px(30); height: Theme.px(26); size: 18; glyph: "star"; filled: win.bookmarked; on: win.bookmarked; tip: win.bookmarked ? "Edit bookmark (Ctrl+D)" : "Bookmark this page (Ctrl+D)"
            onClicked: win.bookmark()
            BookmarkPanel { id: bookmarkPanel; win: box.win; x: parent.width - width; y: parent.height + 6 } }
    }
    property alias bookmarkPanel: bookmarkPanel

    Popup {
        id: drop
        y: parent.height + 4; width: parent.width; padding: 5
        visible: box.typing && box.rows.length > 0
        closePolicy: Popup.NoAutoClose
        focus: false
        background: PanelBack { border.color: Theme.accent }
        contentItem: Column {
            Repeater {
                model: box.rows
                Rectangle {
                    id: row
                    required property int index
                    required property var modelData
                    readonly property bool lit: index === box.picked || (box.picked < 0 && index === 0)
                    readonly property color ink: lit ? Theme.onAccent : Theme.fg
                    width: parent.width; height: Theme.px(33); radius: 4
                    color: lit ? Theme.accent : rowMouse.containsMouse ? Theme.border : "transparent"
                    Glyph { id: g; x: Theme.px(9); height: parent.height; size: 17; text: row.modelData.glyph; color: row.lit ? Theme.onAccent : Theme.dim }
                    Words { id: t; x: Theme.px(38); height: parent.height; width: Math.min(implicitWidth, parent.width * 0.62); text: row.modelData.title; color: row.ink; size: 15 }
                    Words { anchors { left: t.right; leftMargin: 14; right: parent.right; rightMargin: 10 } height: parent.height; text: row.modelData.sub; color: row.lit ? Theme.onAccent : Theme.dim }
                    MouseArea { id: rowMouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.MiddleButton; onPressed: e => e.accepted = true; onClicked: e => box.pick(row.modelData, e.button === Qt.MiddleButton) }
                }
            }
        }
    }
}
