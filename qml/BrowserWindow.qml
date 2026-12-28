import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtWebEngine
import AsheronWeb.Core

ApplicationWindow {
    id: win
    property var app
    property bool isPrivate: false
    readonly property var profile: isPrivate ? Core.privateProfile() : Core.profile
    property alias tabs: tabModel
    property var objects: ({})              // tid -> WebTab
    property int nextId: 1
    property int currentIndex: 0
    property var currentTab: null
    property var closedTabs: []
    property url linkHint
    property bool videoFull: false          // a page fills the screen
    property bool userFull: false           // F11
    property bool leaving: false
    property bool claudeOpen: false
    property real claudeWidth: Theme.px(400)
    readonly property bool bare: videoFull || userFull
    readonly property bool bookmarked: { Store.bookmarks; return currentTab !== null && currentTab.web && Store.isBookmarked(currentTab.address) }

    width: 1280; height: 860; minimumWidth: 460; minimumHeight: 320
    title: (currentTab ? currentTab.title + " - " : "") + (isPrivate ? "AsheronWeb (Private)" : "AsheronWeb")
    color: Theme.bg
    palette { window: Theme.panel; windowText: Theme.fg; base: Theme.bg; text: Theme.fg; button: Theme.raised; buttonText: Theme.fg; highlight: Theme.accent; highlightedText: Theme.onAccent; mid: Theme.border; dark: Theme.border; light: Theme.press; placeholderText: Theme.dim }
    font.family: Theme.font; font.pixelSize: Theme.px(14)

    ListModel { id: tabModel }
    Component { id: tabMaker; WebTab {} }

    // ---- tabs
    function byId(tid) { return objects[tid] || null }
    function indexOf(tid) { for (let i = 0; i < tabModel.count; i++) if (tabModel.get(i).tid === tid) return i; return -1 }
    // how: at, pinned, title, opener, adopt (a new-window request), back (stay on this tab), front, later (load when shown)
    function newTab(url, how) {
        how = how || {}
        const blank = url === undefined, tid = nextId++
        const pinnedCount = countPinned()
        let at = how.at === undefined ? tabModel.count : how.at
        at = how.pinned ? Math.min(at, pinnedCount) : Math.max(at, pinnedCount)
        const t = tabMaker.createObject(pages, { tid: tid, win: win, pinned: how.pinned === true, opener: how.opener || null, savedTitle: how.title || "" })
        objects[tid] = t; objects = Object.assign({}, objects)
        tabModel.insert(at, { tid: tid, pinned: how.pinned === true })
        if (at <= currentIndex && currentTab) currentIndex++
        if (how.adopt && how.opener) how.opener.adopted(t)
        if (how.adopt) t.view.acceptAsNewWindow(how.adopt)
        else if (how.later) t.wanted = String(url)
        else t.go(blank ? (isPrivate ? "asheron://home" : Core.settings.home) : url)
        if (!how.back && !how.later) activate(at)
        if (blank) box.start("")
        app.saveSoon()
        return t
    }
    function countPinned() { let n = 0; while (n < tabModel.count && tabModel.get(n).pinned) n++; return n }
    function activate(i) {
        if (i < 0 || i >= tabModel.count) return
        const t = byId(tabModel.get(i).tid)
        currentIndex = i
        if (currentTab === t) return
        find.close(); linkHint = ""
        if (videoFull && currentTab) currentTab.view.fullScreenCancelled()
        videoFull = false
        currentTab = t
        contentFocus(); showQuestion(); app.saveSoon()
    }
    function activateId(tid) { activate(indexOf(tid)) }
    function step(d) { activate((currentIndex + d + tabModel.count) % tabModel.count) }
    function moveTab(from, to) {
        tabModel.move(from, to, 1)
        currentIndex = currentTab ? indexOf(currentTab.tid) : 0
        app.saveSoon()
    }
    function pin(tid, on) {
        const from = indexOf(tid), t = byId(tid); if (from < 0 || t.pinned === on) return
        const to = on ? countPinned() : countPinned() - 1
        t.pinned = on; tabModel.setProperty(from, "pinned", on); moveTab(from, to)
    }
    function closeTab(tid) {
        const i = indexOf(tid), t = byId(tid); if (i < 0) return
        if (t.address && t.internal !== "home") closedTabs = closedTabs.concat([{ url: t.address, title: t.title, pinned: t.pinned, at: i }]).slice(-25)
        if (tabModel.count === 1) { close(); return }
        const wasFront = currentTab === t, opener = t.opener && indexOf(t.opener.tid) >= 0 ? t.opener.tid : -1
        if (wasFront) activate(opener >= 0 ? indexOf(opener) : i < tabModel.count - 1 ? i + 1 : i - 1)
        tabModel.remove(i)
        dropQuestions(t)
        for (const k in objects) if (objects[k].opener === t) objects[k].opener = null
        delete objects[tid]; objects = Object.assign({}, objects)
        currentIndex = indexOf(currentTab.tid)
        t.visible = false; app.retire(t)
        app.saveSoon()
    }
    function closeMany(tid, which) {
        const at = indexOf(tid), ids = []
        for (let i = 0; i < tabModel.count; i++) { const e = tabModel.get(i); if (e.tid !== tid && !e.pinned && (which === "others" || i > at)) ids.push(e.tid) }
        activate(at); ids.forEach(closeTab)
    }
    function reopen() { if (!closedTabs.length) return; const c = closedTabs[closedTabs.length - 1]; closedTabs = closedTabs.slice(0, -1); newTab(c.url, { at: c.at, pinned: c.pinned, front: true }) }
    function state() {
        const list = []; let current = 0
        for (let i = 0; i < tabModel.count; i++) { const t = byId(tabModel.get(i).tid); if (!t || !t.address || t.address === "about:blank") continue; if (t === currentTab) current = list.length; list.push({ url: t.address, title: t.title, pinned: t.pinned }) }
        return { tabs: list, current: current }
    }
    Timer { interval: 60000; repeat: true; running: Core.settings.sleepTabs; onTriggered: { for (const k in win.objects) if (Date.now() - win.objects[k].used > 20 * 60000) win.objects[k].sleep() } }

    onClosing: { leaving = true; app.closed(win) }

    // ---- small services for the tabs
    function siteIcon(url) { return Core.keptIcon(Core.host(url)) }
    function contentFocus() { if (currentTab) currentTab.view.forceActiveFocus() }
    function say(text) { toast.text = text; toast.opacity = 1; toastGone.restart() }
    function showClaude() { if (Core.settings.claude) claudeOpen = true }
    function askClaude(text, words) { showClaude(); if (text) claudePanel.item.ask(text, words); else claudePanel.item.start(undefined, words) }
    function toggleClaude() { if (claudeOpen) { claudeOpen = false; contentFocus() } else askClaude() }
    readonly property string claudeChat: claudePanel.item ? claudePanel.item.chat : ""
    function showDownloads() { downloadsPanel.open() }
    function editBookmark(url, title) { box.bookmarkPanel.edit(url, title) }
    function bookmark() { if (!currentTab || !currentTab.web || currentTab.failure || currentTab.certificate) return; const u = currentTab.address; if (!bookmarked) Store.addBookmark(u, currentTab.title); const l = Store.bookmarks.find(b => Core.resolve(b.url).toString() === Core.resolve(u).toString()); editBookmark(u, l ? l.title : currentTab.title) }
    function pageFullScreen(on, tab) { if (on && tab !== currentTab) return; videoFull = on; if (on) say("Press Esc to leave full screen") }
    onBareChanged: { if (bare) { before = visibility; showFullScreen() } else if (before === Window.Maximized) showMaximized(); else showNormal() }
    property int before: Window.Windowed
    function savePdf(tab) { const folder = Core.downloadFolder(); tab.view.printToPdf(folder + "/" + Core.freeName(folder, tab.title.replace(/[\/\\]/g, "-").slice(0, 90) + ".pdf")) }
    function findResult(r) { find.total = r.numberOfMatches; find.at = r.activeMatch }
    function openInternal(name) { for (let i = 0; i < tabModel.count; i++) if (byId(tabModel.get(i).tid).internal === name) { activate(i); return } if (currentTab.internal === "home") currentTab.go("asheron://" + name); else newTab("asheron://" + name, { front: true }) }

    // ---- sites that may open pop-ups. A private window forgets them.
    property var popupSites: ({})
    function popupsAllowed(host) { return host !== "" && (popupSites[host] === true || Store.site("popups", host) > 0) }
    function allowPopups(host, on) { if (isPrivate) popupSites = Object.assign({}, popupSites, { [host]: on }); if (!isPrivate || !on) Store.setSite("popups", host, on ? 1 : null) }
    function openStopped(t, url) { newTab(url, { opener: t, at: indexOf(t.tid) + 1 }); t.popups = t.popups.filter(p => p !== url) }     // last: this removes the button

    // ---- questions of pages: camera, location and so on. They wait for their tab.
    property var questions: []
    property var question: null
    function permissionName(type) {
        const P = WebEnginePermission.PermissionType
        return { [P.MediaAudioCapture]: "Microphone", [P.MediaVideoCapture]: "Camera", [P.MediaAudioVideoCapture]: "Camera and microphone", [P.DesktopVideoCapture]: "Screen", [P.DesktopAudioVideoCapture]: "Screen and sound", [P.MouseLock]: "Mouse pointer lock",
            [P.Notifications]: "Notifications", [P.Geolocation]: "Location", [P.ClipboardReadWrite]: "Clipboard", [P.LocalFontsAccess]: "Installed fonts" }[type] || "Permission"
    }
    function ask(tab, p) {
        const P = WebEnginePermission.PermissionType
        if (p.permissionType === P.MouseLock || p.permissionType === P.DesktopVideoCapture || p.permissionType === P.DesktopAudioVideoCapture) { if (tab === currentTab) p.grant(); else p.deny(); return }    // the screen is chosen in the next step
        questions = questions.concat([{ tab: tab, permission: p }]); showQuestion()
    }
    function showQuestion() { question = questions.find(q => q.tab === currentTab) || null }
    function dropQuestions(tab) { if (questions.some(q => q.tab === tab)) { questions = questions.filter(q => q.tab !== tab); showQuestion() } }
    function answer(ok) { const q = question; questions = questions.filter(x => x !== q); showQuestion(); if (ok) q.permission.grant(); else q.permission.deny() }

    function chooseScreen(request) { screenChoice.request = request; screenChoice.open() }

    // ---- layout
    header: Column {
        visible: !win.bare; height: visible ? implicitHeight : 0
        TabStrip { win: win; width: parent.width }
        Rectangle { width: parent.width; height: 2; color: win.isPrivate ? Theme.fg : Theme.accent }
        Rectangle {
            width: parent.width; height: Theme.px(42); color: Theme.panel
            RowLayout {
                anchors { fill: parent; leftMargin: 5; rightMargin: 5 } spacing: 2
                IconButton { id: back; glyph: "arrow_back"; tip: "Back (Alt+Left)"; enabled: win.currentTab !== null && win.currentTab.view.canGoBack; onClicked: win.currentTab.view.goBack(); onPressAndHold: win.historyMenu(back, -1); TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.historyMenu(back, -1) } }
                IconButton { id: forward; glyph: "arrow_forward"; tip: "Forward (Alt+Right)"; enabled: win.currentTab !== null && win.currentTab.view.canGoForward; onClicked: win.currentTab.view.goForward(); onPressAndHold: win.historyMenu(forward, 1); TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.historyMenu(forward, 1) } }
                IconButton { readonly property bool busy: win.currentTab !== null && win.currentTab.loading; glyph: busy ? "close" : "refresh"; tip: busy ? "Stop (Esc)" : "Reload (Ctrl+R)"; onClicked: busy ? win.currentTab.view.stop() : win.currentTab.reload() }
                IconButton { visible: Core.settings.homeButton; glyph: "home"; tip: "Start page"; onClicked: win.currentTab.go(Core.settings.home) }
                Omnibox { id: box; win: win; Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4 }
                IconButton {
                    id: downloadsButton
                    readonly property var running: downloadsPanel.items.filter(d => d.running)
                    visible: downloadsPanel.items.length > 0; glyph: "download"; tip: "Downloads"; on: running.length > 0; onClicked: downloadsPanel.open()
                    Rectangle { visible: downloadsButton.running.length > 0; anchors.bottom: parent.bottom; x: 6; height: 2; color: Theme.accent; width: (parent.width - 12) * (downloadsButton.running.length ? downloadsButton.running[0].part : 0) }
                    DownloadsPanel { id: downloadsPanel; win: win; x: parent.width - width; y: parent.height + 6 }
                }
                PlateButton {
                    id: claudeButton
                    readonly property bool roomy: win.width >= Theme.px(720)      // a narrow window keeps the picture only
                    visible: Core.settings.claude; main: win.claudeOpen; text: "Ask Claude"; Layout.rightMargin: 2
                    implicitWidth: implicitContentWidth + leftPadding + rightPadding; leftPadding: Theme.px(10); rightPadding: leftPadding
                    onClicked: win.toggleClaude()
                    contentItem: Row {
                        spacing: 6
                        Glyph { height: parent.height; size: 17; text: "chat"; color: claudeButton.main ? Theme.onAccent : Theme.fg }
                        Words { visible: claudeButton.roomy; height: parent.height; text: claudeButton.text; elide: Text.ElideNone; color: claudeButton.main ? Theme.onAccent : Theme.fg }
                    }
                    Tip { text: "Ask Claude (Ctrl+Shift+A)"; shown: claudeButton.hovered && !win.claudeOpen }
                }
                Words { visible: win.isPrivate; text: "Private"; color: Theme.dim; Layout.leftMargin: 4 }
                IconButton { id: menuButton; glyph: "more_vert"; tip: "Menu"; onClicked: mainMenu.popup(menuButton, menuButton.width - mainMenu.width, menuButton.height + 6) }
            }
            Rectangle {     // how far the page has loaded
                anchors.bottom: parent.bottom; height: 2; color: Theme.fg
                visible: win.currentTab !== null && win.currentTab.loading
                width: parent.width * (win.currentTab ? win.currentTab.view.loadProgress / 100 : 0)
                Behavior on width { enabled: !Theme.calm; NumberAnimation { duration: 120 } }
            }
        }
        BookmarkBar { win: win; width: parent.width; visible: !win.isPrivate && Core.settings.bookmarkBar; Rectangle { z: -1; anchors.fill: parent; color: Theme.panel } }
        Rectangle { width: parent.width; height: 1; color: Theme.border }
    }
    Item { id: pages; anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: claudePanel.visible ? claudePanel.left : parent.right } }
    Loader {        // stays once it was opened, so that a conversation goes on while the panel is closed
        id: claudePanel
        readonly property var owner: win
        property bool wanted: false
        active: Core.settings.claude && wanted; visible: active && win.claudeOpen && !win.bare
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom } width: Math.min(win.claudeWidth, win.width - 60)
        sourceComponent: ClaudePanel { win: claudePanel.owner; visible: claudePanel.visible }
    }
    onClaudeOpenChanged: if (claudeOpen) claudePanel.wanted = true

    // a question from the page
    Rectangle {
        visible: win.question !== null
        x: 12; y: 12; width: ask.implicitWidth + 32; height: ask.implicitHeight + 28; color: "transparent"
        PanelBack { anchors.fill: parent; border.color: Theme.accent }
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        ColumnLayout {
            id: ask
            anchors.centerIn: parent; spacing: 12
            Words { text: win.question ? (Core.host(win.question.permission.origin) || String(win.question.permission.origin)) + " asks for:" : "" }
            Words { size: 16; font.weight: Font.DemiBold; text: win.question ? win.permissionName(win.question.permission.permissionType) : "" }
            RowLayout { spacing: 8; PlateButton { text: "Allow"; onClicked: win.answer(true) } PlateButton { text: "Block"; onClicked: win.answer(false) } }
        }
    }

    // pop-ups that were stopped
    Rectangle {
        id: stopped
        readonly property var tab: win.currentTab
        readonly property var list: tab ? tab.popups : []
        visible: tab !== null && tab.popupNote && list.length > 0 && !win.bare
        anchors { right: pages.right; rightMargin: 18 } y: find.visible ? find.height + 8 : 12
        width: Math.min(Theme.px(400), pages.width - 36); height: stoppedColumn.implicitHeight + 28; color: "transparent"
        PanelBack { anchors.fill: parent; border.color: Theme.accent }
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        ColumnLayout {
            id: stoppedColumn
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 } spacing: 8
            RowLayout {
                spacing: 8
                Words { Layout.fillWidth: true; size: 16; font.weight: Font.DemiBold; text: stopped.list.length === 1 ? "Pop-up blocked" : stopped.list.length + " pop-ups blocked" }
                IconButton { glyph: "close"; tip: "Close"; onClicked: stopped.tab.popupNote = false }
            }
            Repeater {
                model: stopped.list.slice(-3).reverse()
                RowLayout {
                    id: stoppedRow
                    required property string modelData
                    Layout.fillWidth: true; spacing: 8
                    Words { Layout.fillWidth: true; color: Theme.dim; elide: Text.ElideMiddle; text: Core.isWeb(stoppedRow.modelData) ? stoppedRow.modelData.replace(/^https?:\/\/(www\.)?/, "") : "A window without an address" }
                    PlateButton { visible: Core.isWeb(stoppedRow.modelData); text: "Open"; onClicked: win.openStopped(stopped.tab, stoppedRow.modelData) }
                }
            }
            PlateButton { visible: stopped.tab !== null && stopped.tab.host !== ""; text: "Always allow on this site"; onClicked: { const t = stopped.tab; win.allowPopups(t.host, true); t.popups = []; win.say("Pop-ups from " + t.host + " are allowed from now on") } }
        }
    }

    // find on the page
    Rectangle {
        id: find
        property int total: 0
        property int at: 0
        visible: false
        anchors { right: pages.right; rightMargin: 18 } y: -1; width: Theme.px(360); height: Theme.px(44); color: "transparent"
        function start() { visible = true; what.forceActiveFocus(); what.selectAll(); if (what.text) go(false) }
        function close() { if (!visible) return; visible = false; total = 0; if (currentTab) { currentTab.view.findText(""); contentFocus() } }
        function go(back) { if (!what.text) { total = 0; currentTab.view.findText(""); return } if (back) currentTab.view.findText(what.text, WebEngineView.FindBackward); else currentTab.view.findText(what.text) }
        PanelBack { anchors.fill: parent }
        RowLayout {
            anchors { fill: parent; margins: 7 } spacing: 2
            Field { id: what; Layout.fillWidth: true; placeholderText: "Find on this page"; onTextEdited: find.go(false)
                Keys.onPressed: e => { if (e.key === Qt.Key_Escape) find.close(); else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) find.go(e.modifiers & Qt.ShiftModifier); else return; e.accepted = true } }
            Words { text: what.text ? find.total ? find.at + " of " + find.total : "None" : ""; color: what.text && !find.total ? Theme.accent : Theme.dim; size: 13; Layout.minimumWidth: Theme.px(56); horizontalAlignment: Text.AlignHCenter }
            IconButton { glyph: "keyboard_arrow_up"; tip: "Previous"; onClicked: find.go(true) }
            IconButton { glyph: "keyboard_arrow_down"; tip: "Next"; onClicked: find.go(false) }
            IconButton { glyph: "close"; tip: "Close"; onClicked: find.close() }
        }
    }

    Rectangle {     // where a link goes
        visible: String(win.linkHint) !== ""; anchors.bottom: parent.bottom; color: Theme.raised; border.color: Theme.border
        width: Math.min(hint.implicitWidth + 20, parent.width * 0.6); height: Theme.px(24)
        Words { id: hint; anchors { fill: parent; leftMargin: 10; rightMargin: 10 } text: String(win.linkHint); size: 13; elide: Text.ElideMiddle; color: Theme.dim }
    }
    Rectangle {
        id: toast
        property alias text: toastText.text
        opacity: 0; visible: opacity > 0; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 34
        width: Math.min(toastText.implicitWidth + 36, parent.width - 40); height: Theme.px(38); radius: Theme.radius; color: Theme.raised; border.color: Theme.accent
        Behavior on opacity { enabled: !Theme.calm; NumberAnimation { duration: 140 } }
        Words { id: toastText; anchors { fill: parent; leftMargin: 18; rightMargin: 18 } elide: Text.ElideMiddle; horizontalAlignment: Text.AlignHCenter }
        Timer { id: toastGone; interval: 3600; onTriggered: toast.opacity = 0 }
    }

    Dialog {
        id: screenChoice
        property var request
        property bool answered: false
        anchors.centerIn: Overlay.overlay; width: Theme.px(460); modal: true; padding: 16
        background: PanelBack {}
        onOpened: answered = false
        onClosed: if (!answered && request) request.cancel()
        function pick(kind, i) { answered = true; const r = request; close(); if (kind === "screen") r.selectScreen(r.screensModel.index(i, 0)); else r.selectWindow(r.windowsModel.index(i, 0)) }
        contentItem: ColumnLayout {
            spacing: 6
            Words { text: "What do you want to share?"; size: 16; font.weight: Font.DemiBold; Layout.bottomMargin: 6 }
            Repeater { model: screenChoice.request ? screenChoice.request.screensModel : null; PlateButton { required property int index; required property var model; Layout.fillWidth: true; text: "Screen: " + model.display; onClicked: screenChoice.pick("screen", index) } }
            Repeater { model: screenChoice.request ? screenChoice.request.windowsModel : null; PlateButton { required property int index; required property var model; Layout.fillWidth: true; text: String(model.display).slice(0, 60); onClicked: screenChoice.pick("window", index) } }
            PlateButton { text: "Cancel"; Layout.alignment: Qt.AlignRight; Layout.topMargin: 8; onClicked: screenChoice.close() }
        }
    }

    // ---- menus
    Menu2 {
        id: mainMenu
        Row2 { text: "New tab"; glyph: "add"; keys: "Ctrl+T"; onTriggered: win.newTab() }
        Row2 { text: "New window"; glyph: "open_in_new"; keys: "Ctrl+N"; onTriggered: win.app.openWindow(false) }
        Row2 { text: "New private window"; glyph: "visibility_off"; keys: "Ctrl+Shift+N"; onTriggered: win.app.openWindow(true) }
        Line2 {}
        Row2 { text: "History"; glyph: "history"; keys: "Ctrl+H"; onTriggered: win.openInternal("history") }
        Row2 { text: "Downloads"; glyph: "download"; keys: "Ctrl+J"; onTriggered: win.showDownloads() }
        Row2 { text: "Bookmarks"; glyph: "star"; keys: "Ctrl+Shift+O"; onTriggered: win.openInternal("bookmarks") }
        Row2 { text: "Bookmarks bar"; checkable: true; checked: Core.settings.bookmarkBar; keys: "Ctrl+Shift+B"; onTriggered: Core.set("bookmarkBar", !Core.settings.bookmarkBar) }
        Line2 {}
        Item {
            implicitWidth: Theme.px(260); implicitHeight: Theme.px(34)
            Glyph { x: Theme.px(8); height: parent.height; size: 17; text: "zoom_in" }
            Words { x: Theme.px(34); height: parent.height; text: "Zoom" }
            Row {
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                IconButton { glyph: "remove"; onClicked: win.currentTab.zoomBy(-1) }
                Words { width: Theme.px(46); height: parent.height; horizontalAlignment: Text.AlignHCenter; text: win.currentTab ? Math.round(win.currentTab.view.zoomFactor * 100) + "%" : "" }
                IconButton { glyph: "add"; onClicked: win.currentTab.zoomBy(1) }
                IconButton { glyph: "fullscreen"; tip: "Full screen (F11)"; onClicked: { mainMenu.close(); win.userFull = true } }
            }
        }
        Line2 {}
        Row2 { shown: Core.settings.claude; text: "Ask Claude"; glyph: "chat"; keys: "Ctrl+Shift+A"; onTriggered: win.askClaude() }
        Row2 { text: "Find on page"; glyph: "search"; keys: "Ctrl+F"; onTriggered: find.start() }
        Row2 { text: "Save as PDF"; glyph: "picture_as_pdf"; keys: "Ctrl+P"; onTriggered: win.savePdf(win.currentTab) }
        Row2 { text: "Save page"; glyph: "save"; keys: "Ctrl+S"; onTriggered: win.currentTab.view.triggerWebAction(WebEngineView.SavePage) }
        Row2 { text: "Developer tools"; glyph: "code"; keys: "F12"; onTriggered: win.currentTab.tools = !win.currentTab.tools }
        Line2 {}
        Row2 { text: "Settings"; glyph: "settings"; keys: "Ctrl+,"; onTriggered: win.openInternal("settings") }
        Row2 { text: "Quit"; glyph: "logout"; keys: "Ctrl+Shift+Q"; onTriggered: win.quitAll() }
    }
    function quitAll() { app.save(); app.quitting = true; Qt.quit() }

    Menu2 {
        id: goMenu
        property int way
        Instantiator {
            id: goItems
            delegate: Row2 { required property int index; required property var model; text: model.title || model.url; onTriggered: win.currentTab.view.goBackOrForward(goMenu.way * (index + 1)) }
            onObjectAdded: (i, o) => goMenu.insertItem(i, o)
            onObjectRemoved: (i, o) => goMenu.removeItem(o)
        }
        onClosed: goItems.model = null
    }
    function historyMenu(button, way) { goMenu.way = way; goItems.model = way < 0 ? currentTab.view.history.backItems : currentTab.view.history.forwardItems; goMenu.popup(button, 0, button.height + 4) }

    function pageMenu(tab, r) {
        const m = pageMenuItem
        m.tab = tab; m.link = String(r.linkUrl); m.media = String(r.mediaUrl); m.kind = r.mediaType; m.words = r.selectedText; m.editable = r.isContentEditable; m.flags = r.editFlags; m.spelling = r.misspelledWord ? r.spellCheckerSuggestions : []
        m.popup(tab.view, r.position.x, r.position.y)
    }
    Menu2 {
        id: pageMenuItem
        property var tab: null
        property string link
        property string media
        property int kind: 0
        property string words
        property bool editable: false
        property int flags: 0
        property var spelling: []
        readonly property bool image: kind === ContextMenuRequest.MediaTypeImage
        readonly property bool film: kind === ContextMenuRequest.MediaTypeVideo || kind === ContextMenuRequest.MediaTypeAudio
        readonly property bool plain: !link && !image && !film && !words && !editable
        function act(a) { tab.view.triggerWebAction(a) }
        Instantiator {
            model: pageMenuItem.spelling
            delegate: Row2 { required property string modelData; text: modelData; onTriggered: pageMenuItem.tab.view.replaceMisspelledWord(modelData) }
            onObjectAdded: (i, o) => pageMenuItem.insertItem(i, o)
            onObjectRemoved: (i, o) => pageMenuItem.removeItem(o)
        }
        Row2 { shown: pageMenuItem.link !== ""; text: "Open link in new tab"; glyph: "tab"; onTriggered: win.newTab(pageMenuItem.link, { at: win.indexOf(pageMenuItem.tab.tid) + 1, back: true, opener: pageMenuItem.tab }) }
        Row2 { shown: pageMenuItem.link !== ""; text: "Open link in new window"; glyph: "open_in_new"; onTriggered: win.app.openWindow(win.isPrivate, [{ url: pageMenuItem.link }]) }
        Row2 { shown: pageMenuItem.link !== "" && !win.isPrivate; text: "Open link in private window"; glyph: "visibility_off"; onTriggered: win.app.open(true, [pageMenuItem.link]) }
        Row2 { shown: pageMenuItem.link !== ""; text: "Save link as file"; glyph: "download"; onTriggered: pageMenuItem.act(WebEngineView.DownloadLinkToDisk) }
        Row2 { shown: pageMenuItem.link !== ""; text: "Copy link address"; glyph: "link"; onTriggered: Core.copy(pageMenuItem.link) }
        Line2 { shown: pageMenuItem.link !== "" }
        Row2 { shown: pageMenuItem.image; text: "Open image in new tab"; glyph: "image"; onTriggered: win.newTab(pageMenuItem.media, { back: true, at: win.indexOf(pageMenuItem.tab.tid) + 1 }) }
        Row2 { shown: pageMenuItem.image; text: "Save image"; glyph: "download"; onTriggered: pageMenuItem.act(WebEngineView.DownloadImageToDisk) }
        Row2 { shown: pageMenuItem.image; text: "Copy image"; glyph: "content_copy"; onTriggered: pageMenuItem.act(WebEngineView.CopyImageToClipboard) }
        Row2 { shown: pageMenuItem.image; text: "Copy image address"; glyph: "link"; onTriggered: Core.copy(pageMenuItem.media) }
        Row2 { shown: pageMenuItem.film; text: "Play or pause"; glyph: "play_pause"; onTriggered: pageMenuItem.act(WebEngineView.ToggleMediaPlayPause) }
        Row2 { shown: pageMenuItem.film; text: "Repeat"; glyph: "repeat"; onTriggered: pageMenuItem.act(WebEngineView.ToggleMediaLoop) }
        Row2 { shown: pageMenuItem.film; text: "Save"; glyph: "download"; onTriggered: pageMenuItem.act(WebEngineView.DownloadMediaToDisk) }
        Line2 { shown: pageMenuItem.image || pageMenuItem.film }
        Row2 { shown: pageMenuItem.editable; text: "Undo"; glyph: "undo"; keys: "Ctrl+Z"; enabled: pageMenuItem.flags & ContextMenuRequest.CanUndo; onTriggered: pageMenuItem.act(WebEngineView.Undo) }
        Row2 { shown: pageMenuItem.editable; text: "Cut"; glyph: "content_cut"; keys: "Ctrl+X"; enabled: pageMenuItem.flags & ContextMenuRequest.CanCut; onTriggered: pageMenuItem.act(WebEngineView.Cut) }
        Row2 { shown: pageMenuItem.editable || pageMenuItem.words !== ""; text: "Copy"; glyph: "content_copy"; keys: "Ctrl+C"; enabled: pageMenuItem.words !== ""; onTriggered: pageMenuItem.act(WebEngineView.Copy) }
        Row2 { shown: pageMenuItem.editable; text: "Paste"; glyph: "content_paste"; keys: "Ctrl+V"; enabled: pageMenuItem.flags & ContextMenuRequest.CanPaste; onTriggered: pageMenuItem.act(WebEngineView.Paste) }
        Row2 { shown: pageMenuItem.editable; text: "Select all"; keys: "Ctrl+A"; onTriggered: pageMenuItem.act(WebEngineView.SelectAll) }
        Row2 { shown: pageMenuItem.words !== ""; text: "Search " + Core.searchName() + " for “" + pageMenuItem.words.trim().slice(0, 24) + (pageMenuItem.words.trim().length > 24 ? "…" : "") + "”"; glyph: "search"; onTriggered: win.newTab(Core.searchUrl(pageMenuItem.words.trim()), { front: true, at: win.indexOf(pageMenuItem.tab.tid) + 1, opener: pageMenuItem.tab }) }
        Row2 { shown: Core.settings.claude && pageMenuItem.words !== "" && pageMenuItem.tab !== null && pageMenuItem.tab.web; text: "Ask Claude about this"; glyph: "chat"; onTriggered: win.askClaude("", pageMenuItem.words.trim()) }
        Row2 { shown: pageMenuItem.plain; text: "Back"; glyph: "arrow_back"; keys: "Alt+Left"; enabled: pageMenuItem.tab !== null && pageMenuItem.tab.view.canGoBack; onTriggered: pageMenuItem.act(WebEngineView.Back) }
        Row2 { shown: pageMenuItem.plain; text: "Forward"; glyph: "arrow_forward"; keys: "Alt+Right"; enabled: pageMenuItem.tab !== null && pageMenuItem.tab.view.canGoForward; onTriggered: pageMenuItem.act(WebEngineView.Forward) }
        Row2 { shown: pageMenuItem.plain; text: "Reload"; glyph: "refresh"; keys: "Ctrl+R"; onTriggered: pageMenuItem.tab.reload() }
        Line2 { shown: pageMenuItem.plain }
        Row2 { shown: pageMenuItem.plain; text: "Save page"; glyph: "save"; keys: "Ctrl+S"; onTriggered: pageMenuItem.act(WebEngineView.SavePage) }
        Row2 { shown: pageMenuItem.plain; text: "Save as PDF"; glyph: "picture_as_pdf"; keys: "Ctrl+P"; onTriggered: win.savePdf(pageMenuItem.tab) }
        Row2 { shown: pageMenuItem.plain; text: "View page source"; glyph: "code"; keys: "Ctrl+U"; onTriggered: pageMenuItem.act(WebEngineView.ViewSource) }
        Line2 {}
        Row2 { text: "Inspect"; glyph: "frame_inspect"; keys: "F12"; onTriggered: { pageMenuItem.tab.tools = true; pageMenuItem.act(WebEngineView.InspectElement) } }
    }

    // ---- keys, as in Chrome
    component Key: Shortcut { context: Qt.WindowShortcut }
    Key { sequences: ["Ctrl+T"]; onActivated: win.newTab() }
    Key { sequences: ["Ctrl+N"]; onActivated: win.app.openWindow(false) }
    Key { sequences: ["Ctrl+Shift+N"]; onActivated: win.app.openWindow(true) }
    Key { sequences: ["Ctrl+W", "Ctrl+F4"]; onActivated: win.closeTab(win.currentTab.tid) }
    Key { sequences: ["Ctrl+Shift+W"]; onActivated: win.close() }
    Key { sequences: ["Ctrl+Shift+T"]; onActivated: win.reopen() }
    Key { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; onActivated: win.step(1) }
    Key { sequences: ["Ctrl+Shift+Tab", "Ctrl+Shift+Backtab", "Ctrl+PgUp"]; onActivated: win.step(-1) }
    Instantiator { model: 8; delegate: Key { required property int index; sequences: ["Ctrl+" + (index + 1), "Alt+" + (index + 1)]; onActivated: win.activate(index) } }
    Key { sequences: ["Ctrl+9", "Alt+9"]; onActivated: win.activate(tabModel.count - 1) }
    Key { sequences: ["Ctrl+Shift+PgUp"]; onActivated: if (win.currentIndex > (win.currentTab.pinned ? 0 : win.countPinned())) win.moveTab(win.currentIndex, win.currentIndex - 1) }
    Key { sequences: ["Ctrl+Shift+PgDown"]; onActivated: if (win.currentIndex < (win.currentTab.pinned ? win.countPinned() : tabModel.count) - 1) win.moveTab(win.currentIndex, win.currentIndex + 1) }
    Key { sequences: ["Ctrl+L", "Alt+D", "F6"]; onActivated: box.start() }
    Key { sequences: ["Ctrl+K", "Ctrl+E"]; onActivated: box.start("") }
    Key { sequences: ["Ctrl+R", "F5"]; onActivated: win.currentTab.reload() }
    Key { sequences: ["Ctrl+Shift+R", "Shift+F5", "Ctrl+F5"]; onActivated: win.currentTab.reload(true) }
    Key { sequences: ["Alt+Left", "Back"]; onActivated: win.currentTab.view.goBack() }
    Key { sequences: ["Alt+Right", "Forward"]; onActivated: win.currentTab.view.goForward() }
    Key { sequences: ["Alt+Home"]; onActivated: win.currentTab.go(Core.settings.home) }
    Key { sequences: ["Ctrl+F"]; onActivated: find.start() }
    Key { sequences: ["Ctrl+G", "F3"]; onActivated: find.visible ? find.go(false) : find.start() }
    Key { sequences: ["Ctrl+Shift+G", "Shift+F3"]; onActivated: if (find.visible) find.go(true) }
    Key { sequences: ["Ctrl+Shift+A"]; enabled: Core.settings.claude; onActivated: win.toggleClaude() }
    Key { sequences: ["Ctrl+D"]; onActivated: win.bookmark() }
    Key { sequences: ["Ctrl+Shift+B"]; onActivated: Core.set("bookmarkBar", !Core.settings.bookmarkBar) }
    Key { sequences: ["Ctrl+Shift+O"]; onActivated: win.openInternal("bookmarks") }
    Key { sequences: ["Ctrl+H"]; onActivated: win.openInternal("history") }
    Key { sequences: ["Ctrl+J"]; onActivated: win.showDownloads() }
    Key { sequences: ["Ctrl+,"]; onActivated: win.openInternal("settings") }
    Key { sequences: ["Ctrl++", "Ctrl+=", "Ctrl+Shift+="]; onActivated: win.currentTab.zoomBy(1) }
    Key { sequences: ["Ctrl+-"]; onActivated: win.currentTab.zoomBy(-1) }
    Key { sequences: ["Ctrl+0"]; onActivated: win.currentTab.zoom(1) }
    Key { sequences: ["Ctrl+P"]; onActivated: win.savePdf(win.currentTab) }
    Key { sequences: ["Ctrl+S"]; onActivated: win.currentTab.view.triggerWebAction(WebEngineView.SavePage) }
    Key { sequences: ["Ctrl+U"]; onActivated: win.currentTab.view.triggerWebAction(WebEngineView.ViewSource) }
    Key { sequences: ["F12", "Ctrl+Shift+I"]; onActivated: win.currentTab.tools = !win.currentTab.tools }
    Key { sequences: ["Ctrl+M"]; onActivated: win.currentTab.view.audioMuted = !win.currentTab.view.audioMuted }
    Key { sequences: ["F11"]; onActivated: { if (win.videoFull) win.currentTab.view.fullScreenCancelled(); win.userFull = !win.userFull } }
    Key { sequences: ["Ctrl+Shift+Q"]; onActivated: win.quitAll() }
    Key { sequences: ["Esc"]; enabled: win.videoFull || find.visible || (win.currentTab !== null && win.currentTab.loading && !box.typing); onActivated: { if (win.videoFull) win.currentTab.view.fullScreenCancelled(); else if (find.visible) find.close(); else win.currentTab.view.stop() } }
}
