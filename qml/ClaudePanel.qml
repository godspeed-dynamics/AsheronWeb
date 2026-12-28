import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import AsheronWeb.Core

// The conversation with Claude, beside the page.
Rectangle {
    id: p
    required property var win
    property bool sharing: true             // the page in front goes along with the next message
    property string quote                   // selected text to ask about
    property string last                    // to send again after signing in
    property string chat                    // the saved chat this is, once something was said
    property string earlier                 // what was said before it was opened again, for the next message
    property bool browsing: false           // the list of saved chats is open
    readonly property bool keeps: !win.isPrivate && Core.settings.claudeKeep
    property var saved: []
    property string trouble                 // missing or signin
    property bool waiting: false            // the last message was not answered because of that
    property bool joining: false            // the person is making an account
    function web(address) { win.newTab(address, { front: true, opener: tab }) }
    // Before the first message: is there a sign-in? Also when the person comes back from installing or signing in elsewhere.
    function check() { if (visible && claude.account !== "in" && !claude.signingIn) claude.checkAccount() }
    onVisibleChanged: check()
    Connections { target: p.win; function onActiveChanged() { if (p.win.active) p.check() } }
    readonly property var tab: win.currentTab
    readonly property bool page: tab !== null && tab.web && !tab.failure && !tab.certificate
    readonly property var models: ({ opus: "Opus", sonnet: "Sonnet", haiku: "Haiku" })
    color: Theme.panel

    function start(text, words) { if (words) quote = words.slice(0, 8000); if (text !== undefined) input.text = text; input.forceActiveFocus(); input.cursorPosition = input.length }
    function ask(text, words) { if (words !== undefined) quote = words.slice(0, 8000); if (claude.working) { start(text); return } send(text) }
    function send(text) {
        text = text.trim(); if (!text || claude.working) return
        const safe = o => JSON.stringify(o).replace(/</g, "\\u003c"), share = sharing && page
        const about = tab.searched ? { tab: tab.tid, page: "Search results", searched_for: tab.searched.slice(0, 500) } : share ? { tab: tab.tid, title: tab.title.slice(0, 300), address: tab.address.replace(/#.*$/, "").slice(0, 1000) } : { tab: tab.tid, page: page ? "The person chose not to share the page in front" : tab.internal === "home" ? "The empty start page" : "Not a web page" }
        about.today = new Date().toLocaleDateString(Qt.locale("en_US"), "dddd d MMMM yyyy")
        if (share) hands.share(tab); else hands.home = tab.tid
        if (quote) about.selected_on_page = quote
        list.append({ who: "you", body: text, html: "", glyph: quote ? "“" + quote.slice(0, 200).trim() + (quote.length > 200 ? "…" : "") + "”" : "" })
        input.forceActiveFocus()
        last = (earlier ? "<earlier_chat>" + safe(earlier) + "</earlier_chat>\n" : "") + "<browser>" + safe(about) + "</browser>\n" + text
        earlier = ""; browsing = false
        if (!chat) chat = Core.newId()
        keep()
        quote = ""; trouble = ""; input.clear(); view.stick = true
        claude.send(last)
    }
    function fresh() { claude.reset(); hands.forget(); list.clear(); trouble = claude.account === "out" ? "signin" : claude.account === "missing" ? "missing" : ""; waiting = false; joining = false; quote = ""; last = ""; chat = ""; earlier = ""; browsing = false; writing = false; input.forceActiveFocus() }
    // ---- saved chats
    function lines() { const l = []; for (let i = 0; i < list.count; i++) { const e = list.get(i); if (e.who !== "error" && e.body) l.push({ who: e.who, body: e.body, glyph: e.glyph }) } return l }
    function keep() {
        if (!keeps || !chat) return
        const l = lines(), first = l.find(e => e.who === "you"); if (!first) return
        Store.saveChat(chat, first.body.replace(/\s+/g, " ").slice(0, 120), l)
    }
    function open(id) {
        const other = win.app.windows.find(w => w !== win && w.claudeChat === id)
        if (other) { browsing = false; other.showClaude(); other.raise(); other.requestActivate(); return }
        if (id === chat) { browsing = false; return }
        const l = Store.chat(id); fresh()
        for (const e of l) list.append({ who: e.who, body: e.body, html: e.who === "claude" ? shown(e.body) : "", glyph: e.glyph || "" })
        // Newest last; when it is long, the oldest part stays behind.
        let said = l.filter(e => e.who === "you" || e.who === "claude").map(e => (e.who === "you" ? "Person: " : "Claude: ") + (e.who === "you" && e.glyph ? e.glyph + " " : "") + e.body).join("\n\n")
        chat = id; earlier = said.length > 60000 ? "(older part left out)\n" + said.slice(-60000) : said
        view.stick = true
    }
    function remove(id) { if (id === chat) fresh(); Store.forgetChat(id) }
    function when(s) { const d = new Date(s * 1000), days = Math.floor((new Date().setHours(0, 0, 0, 0) - new Date(d).setHours(0, 0, 0, 0)) / 86400000); return days <= 0 ? d.toLocaleTimeString(Qt.locale("en_US"), "h:mm AP") : days === 1 ? "Yesterday" : d.toLocaleDateString(Qt.locale("en_US"), days < 300 ? "MMM d" : "MMM d, yyyy") }
    function refresh() { saved = win.isPrivate ? [] : Store.chats() }
    Component.onCompleted: { refresh(); check() }
    Connections { target: Store; function onChatsChanged() { p.refresh() } }
    function shown(text) { return claude.html(text).replace(/color:#[0-9a-f]{6}/g, "color:" + Theme.accent) }
    function add(who, body, glyph) { settle(); list.append({ who: who, body: body, html: "", glyph: glyph || "" }) }
    function settle() { if (render.running) { render.stop(); render.show() } writing = false }
    property bool writing: false

    Claude {
        id: claude
        model: Core.settings.claudeModel
        onText: more => { if (!p.writing) { list.append({ who: "claude", body: "", html: "", glyph: "" }); p.writing = true } const i = list.count - 1; list.setProperty(i, "body", list.get(i).body + more); if (!render.running) render.start() }
        onNote: text => p.add("step", text, "more_horiz")
        onFinished: { p.settle(); p.keep(); if (!p.visible) p.win.say("The answer is ready") }
        onProblem: (kind, text) => { p.settle(); if (kind === "error") p.add("error", text, "error"); else { p.trouble = kind; p.waiting = p.last !== "" && (p.waiting || list.count > 0 && list.get(list.count - 1).who === "you"); if (text) p.add("error", text, "error") } }
        onAccountChanged: {
            if (account === "out") p.trouble = "signin"
            else if (account === "missing") p.trouble = "missing"
            else if (account === "in") { p.joining = false; p.trouble = ""; if (p.waiting) again.start(); else if (p.visible) input.forceActiveFocus() }
        }
    }
    Timer { id: again; interval: 300; onTriggered: { p.waiting = false; if (p.last) claude.send(p.last) } }
    Timer { id: render; interval: 60; onTriggered: show(); function show() { const i = list.count - 1; if (i >= 0 && list.get(i).who === "claude") list.setProperty(i, "html", p.shown(list.get(i).body)) } }
    Hands { id: hands; win: p.win; mind: claude; onStep: (glyph, text) => p.add("step", text, glyph) }
    ListModel { id: list; dynamicRoles: false }
    onTabChanged: sharing = true

    ColumnLayout {
        anchors { fill: parent; leftMargin: 1 } spacing: 0
        RowLayout {
            Layout.fillWidth: true; Layout.preferredHeight: Theme.px(42); Layout.leftMargin: 14; Layout.rightMargin: 5; spacing: 2
            Words { text: "Ask AI"; size: 15; font.weight: Font.DemiBold }
            IconButton {
                id: modelButton; implicitWidth: modelRow.implicitWidth + 16; Layout.leftMargin: 4; tip: "Model"; onClicked: modelMenu.popup(modelButton, 0, height + 4)
                contentItem: Item { Row { id: modelRow; anchors.centerIn: parent; Words { text: p.models[Core.settings.claudeModel]; size: 13; color: Theme.dim; anchors.verticalCenter: parent.verticalCenter } Glyph { text: "arrow_drop_down"; size: 17; color: Theme.dim } } }
            }
            Item { Layout.fillWidth: true }
            IconButton { visible: p.saved.length > 0; glyph: "history"; tip: "Saved chats"; on: p.browsing; onClicked: p.browsing = !p.browsing }
            IconButton { glyph: "edit_square"; tip: "New chat"; enabled: list.count > 0 || claude.working; onClicked: p.fresh() }
            IconButton { glyph: "close"; tip: "Close (Ctrl+Shift+A)"; onClicked: p.win.claudeOpen = false }
            Menu2 { id: modelMenu
                Row2 { text: "Opus"; keys: "Most capable"; checkable: true; checked: Core.settings.claudeModel === "opus"; onTriggered: Core.set("claudeModel", "opus") }
                Row2 { text: "Sonnet"; keys: "Balanced"; checkable: true; checked: Core.settings.claudeModel === "sonnet"; onTriggered: Core.set("claudeModel", "sonnet") }
                Row2 { text: "Haiku"; keys: "Quickest"; checkable: true; checked: Core.settings.claudeModel === "haiku"; onTriggered: Core.set("claudeModel", "haiku") }
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.border }

        Flickable {
            id: view
            property bool stick: true       // stays at the newest line until the person scrolls up
            visible: !p.browsing
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            contentHeight: talk.implicitHeight + 28; boundsBehavior: Flickable.StopAtBounds
            onContentHeightChanged: if (stick) contentY = Math.max(0, contentHeight - height)
            onHeightChanged: if (stick) contentY = Math.max(0, contentHeight - height)
            onMovementEnded: stick = contentY > contentHeight - height - 30
            WheelHandler { onWheel: e => { const dy = e.pixelDelta.y || e.angleDelta.y * 0.8; view.contentY = Math.max(0, Math.min(Math.max(0, view.contentHeight - view.height), view.contentY - dy)); view.stick = view.contentY > view.contentHeight - view.height - 30 } }
            ScrollBar.vertical: ScrollBar { policy: view.contentHeight > view.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff; contentItem: Rectangle { implicitWidth: 5; radius: 3; color: parent.pressed ? Theme.accent : Theme.press } }

            Column {
                id: talk
                x: 14; y: 14; width: view.width - 28; spacing: 10

                Column {        // nothing said yet
                    visible: list.count === 0 && p.trouble === ""; width: parent.width; spacing: 8
                    Words { width: parent.width; size: 20; font.weight: Font.DemiBold; wrapMode: Text.Wrap; elide: Text.ElideNone; text: p.page ? "Ask about this page" : "What do you need?" }
                    Words { width: parent.width; color: Theme.dim; wrapMode: Text.Wrap; elide: Text.ElideNone; lineHeight: 1.25; bottomPadding: 6
                        text: "Claude can also search, open sites and fill things in for you. It asks before it uses a site. What you ask and the pages it reads are sent to Claude." }
                    Repeater {
                        model: p.page ? ["Summarise this page", "Explain this page in simple words", "What should I know before I trust this page?"] : []
                        PlateButton { required property string modelData; text: modelData; onClicked: { p.sharing = true; p.send(modelData) } }
                    }
                    Words { visible: p.saved.length > 0; text: "Go on with"; color: Theme.dim; size: 13; topPadding: 14 }
                    Repeater { model: p.saved.slice(0, 3); SavedChat { required property var modelData; width: talk.width; chat: modelData; panel: p } }
                }
                Repeater {
                    model: list
                    Loader {
                        id: entry
                        required property string who
                        required property string body
                        required property string html
                        required property string glyph
                        width: talk.width
                        sourceComponent: who === "you" ? mine : who === "claude" ? theirs : line
                        Component { id: mine
                            Rectangle { implicitHeight: said.implicitHeight + 18; radius: 6; color: Theme.raised; border.color: Theme.border
                                Column { id: said; x: 11; y: 9; width: parent.width - 22; spacing: 5
                                    Words { visible: text !== ""; width: parent.width; text: entry.glyph; color: Theme.dim; size: 13; wrapMode: Text.Wrap; maximumLineCount: 3 }
                                    TextEdit { width: parent.width; text: entry.body; textFormat: TextEdit.PlainText; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; color: Theme.fg; selectionColor: Theme.accent; selectedTextColor: Theme.onAccent; font.family: Theme.font; font.pixelSize: Theme.px(14) } } } }
                        Component { id: theirs
                            TextEdit { text: entry.html; textFormat: TextEdit.RichText; readOnly: true; selectByMouse: true; wrapMode: TextEdit.Wrap; color: Theme.fg; selectionColor: Theme.accent; selectedTextColor: Theme.onAccent; font.family: Theme.font; font.pixelSize: Theme.px(15)
                                palette.link: Theme.accent
                                onLinkActivated: link => { if (Core.isWeb(link)) p.win.newTab(link, { opener: p.tab, at: p.win.currentIndex + 1 }) }
                                onLinkHovered: link => p.win.linkHint = link
                                HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.IBeamCursor } } }
                        Component { id: line
                            Item { implicitHeight: Math.max(g.implicitHeight, t.implicitHeight)
                                Glyph { id: g; text: entry.glyph; size: 16; color: entry.who === "error" ? Theme.accent : Theme.dim }
                                Words { id: t; x: Theme.px(24); width: parent.width - x; text: entry.body; size: 13; color: entry.who === "error" ? Theme.fg : Theme.dim; wrapMode: Text.Wrap; maximumLineCount: entry.who === "error" ? 12 : 3 } } }
                    }
                }
                Row {           // working: a line that carries a signal
                    visible: claude.working && !hands.question; spacing: 3; height: 14
                    Repeater { id: bars; model: 14; Rectangle { required property int index; anchors.verticalCenter: parent.verticalCenter; width: 4; height: Theme.calm ? 4 : (index * 7 + pulse.n * 5) % 11 + 2; color: Theme.accent; opacity: Theme.calm ? 0.8 : (index + pulse.n) % 14 < 5 ? 1 : 0.3 } }
                    Timer { id: pulse; property int n: 0; interval: 110; repeat: true; running: parent.visible && p.visible && !Theme.calm; onTriggered: n++ }
                }
                Rectangle {     // a question before something is done
                    visible: hands.question !== null; width: parent.width; height: card.implicitHeight + 28; radius: 6; color: Theme.bg; border.color: Theme.accent
                    Column { id: card; x: 14; y: 14; width: parent.width - 28; spacing: 9
                        Words { width: parent.width; size: 16; font.weight: Font.DemiBold; wrapMode: Text.Wrap; maximumLineCount: 5; text: hands.question ? hands.question.title : "" }
                        Words { width: parent.width; color: Theme.dim; wrapMode: Text.Wrap; maximumLineCount: 14; lineHeight: 1.2; text: hands.question ? hands.question.text : "" }
                        Flow { width: parent.width; spacing: 8
                            PlateButton { main: true; text: hands.question ? hands.question.yes : ""; onClicked: { hands.reply("yes"); input.forceActiveFocus() } }
                            PlateButton { visible: hands.question !== null && hands.question.all !== ""; text: hands.question ? hands.question.all : ""; onClicked: { hands.reply("all"); input.forceActiveFocus() } }
                            PlateButton { text: "No"; onClicked: { hands.reply("no"); input.forceActiveFocus() } } } }
                }
                Column {        // Claude Code is missing or signed out. Everybody uses their own account; signing in happens on Claude's own page.
                    id: door
                    readonly property bool missing: p.trouble === "missing"
                    visible: p.trouble !== ""; width: parent.width; spacing: 10
                    Words { width: parent.width; size: 20; font.weight: Font.DemiBold; wrapMode: Text.Wrap; elide: Text.ElideNone; text: claude.signingIn ? "Finish signing in" : p.joining ? "Create your account" : door.missing ? "Install Claude Code first" : "Sign in to Claude" }
                    Words { width: parent.width; color: Theme.dim; wrapMode: Text.Wrap; elide: Text.ElideNone; lineHeight: 1.25; bottomPadding: 4
                        text: claude.signingIn ? "Claude's sign-in page is open in a browser tab." + (p.waiting ? " Your question is sent when you are done." : " Come back here when you are done.")
                            : p.joining ? "1. Make the account on Claude's own page, in the tab that just opened.\n2. Choose a paid plan there. The free plan does not work in this panel.\n3. Come back here and " + (door.missing ? "install Claude Code." : "sign in.")
                            : door.missing ? "This panel runs on Claude Code, a free program from Anthropic. Install it and come back: the panel notices by itself."
                            : "Use your own Claude account. You sign in on Claude's own page, so AsheronWeb never sees your password.\n\nYou need a paid Claude plan, or a Console account where you pay for what you use." }
                    PlateButton { visible: claude.signingIn; text: "Cancel"; onClicked: claude.cancelSignIn() }
                    PlateButton { visible: !claude.signingIn && !door.missing; main: true; text: "Sign in"; onClicked: claude.signIn() }
                    PlateButton { visible: !claude.signingIn && door.missing; main: true; text: "How to install"; onClicked: p.web("https://code.claude.com/docs/en/setup") }
                    PlateButton { visible: !claude.signingIn && !p.joining; text: "Create a Claude account"; onClicked: { p.joining = true; p.web("https://claude.ai/login") } }
                    PlateButton { visible: !claude.signingIn && p.joining; text: "Compare the plans"; onClicked: p.web("https://claude.com/pricing") }
                    PlateButton { visible: !claude.signingIn && !p.joining && !door.missing; text: "Sign in with a Console account"; onClicked: claude.signIn(true) }
                    PlateButton { visible: !claude.signingIn && p.joining; text: "Back"; onClicked: p.joining = false }
                }
            }
        }

        ListView {
            visible: p.browsing; Layout.fillWidth: true; Layout.fillHeight: true; Layout.margins: 10; clip: true; boundsBehavior: Flickable.StopAtBounds
            model: p.browsing ? p.saved : []
            header: Words { text: "Saved chats"; size: 20; font.weight: Font.DemiBold; leftPadding: 4; bottomPadding: 8 }
            delegate: SavedChat { required property var modelData; width: ListView.view.width; chat: modelData; panel: p }
            onCountChanged: if (p.browsing && !p.saved.length) p.browsing = false
            ScrollBar.vertical: ScrollBar { contentItem: Rectangle { implicitWidth: 5; radius: 3; color: Theme.press } }
        }
        Rectangle {
            Layout.fillWidth: true; Layout.margins: 10; Layout.preferredHeight: write.implicitHeight + 12
            radius: 6; color: Theme.bg; border.color: input.activeFocus ? Theme.accent : Theme.border
            ColumnLayout {
                id: write
                anchors { fill: parent; margins: 6 } spacing: 4
                RowLayout {     // what goes along
                    visible: p.page; Layout.fillWidth: true; spacing: 4; Layout.leftMargin: 4
                    Glyph { text: p.quote ? "format_quote" : p.sharing ? "article" : "visibility_off"; size: 15; color: Theme.dim }
                    Words { Layout.fillWidth: true; size: 13; color: Theme.dim; text: p.quote ? p.quote.replace(/\s+/g, " ") : p.sharing ? p.tab.title : "This page is not shared" }
                    IconButton { implicitWidth: Theme.px(24); implicitHeight: Theme.px(22); size: 15; ink: Theme.dim; glyph: p.quote || p.sharing ? "close" : "add"; tip: p.quote ? "Remove the selection" : p.sharing ? "Do not share this page" : "Share this page"; onClicked: { if (p.quote) p.quote = ""; else p.sharing = !p.sharing } }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 4
                    ScrollView {
                        Layout.fillWidth: true; Layout.preferredHeight: Math.min(Theme.px(170), Math.max(Theme.px(32), input.implicitHeight))
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                        TextArea {
                            id: input
                            wrapMode: TextArea.Wrap; textFormat: TextEdit.PlainText; background: null; padding: 6; selectByMouse: true
                            font.family: Theme.font; font.pixelSize: Theme.px(15); color: Theme.fg; placeholderTextColor: Theme.dim; selectionColor: Theme.accent; selectedTextColor: Theme.onAccent
                            placeholderText: "Ask AI"
                            Accessible.name: "Message to Claude"
                            Keys.onPressed: e => {
                                if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { p.send(text); e.accepted = true }
                                else if (e.key === Qt.Key_Escape) { if (claude.working) claude.stop(); else p.win.contentFocus(); e.accepted = true }
                            }
                        }
                    }
                    IconButton { Layout.alignment: Qt.AlignBottom; glyph: claude.working ? "stop" : "arrow_upward"; filled: claude.working; on: claude.working || input.text.trim() !== ""; enabled: on; tip: claude.working ? "Stop (Esc)" : "Send (Enter)"; onClicked: claude.working ? claude.stop() : p.send(input.text) }
                }
            }
        }
    }
    Rectangle { width: 1; height: parent.height; color: edge.containsMouse || edge.pressed ? Theme.accent : Theme.border }
    MouseArea { id: edge; x: -3; width: 7; height: parent.height; hoverEnabled: true; cursorShape: Qt.SizeHorCursor; preventStealing: true
        onPositionChanged: e => { if (pressed) p.win.claudeWidth = Math.max(Theme.px(300), Math.min(p.win.width - 360, p.width - e.x + 3)) } }
}
