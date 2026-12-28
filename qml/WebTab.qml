import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtWebChannel
import QtWebEngine
import AsheronWeb.Core

// One tab: the page, and what may lie over it (load errors, questions, developer tools).
Item {
    id: tab
    required property int tid
    required property var win
    property var opener: null
    property bool pinned: false
    property string wanted: ""              // an address that loads when the tab is first shown
    property string savedTitle: ""
    property var failure: null              // { title, text, url, plain }
    property var certificate: null          // a certificate question that waits for an answer
    property bool badCertificate: false
    property bool crashed: false
    property int blocked: 0
    property double used: Date.now()
    property bool tools: false
    property bool shieldFlip: false         // read again after the shield changed

    property var popups: []                 // addresses of blocked pop-ups, newest last
    property bool popupNote: false          // the notice about them is open
    property var from: null                 // the tab whose page opened this one, and
    property string fromPage: ""            // that page, for as long as a redirect may still lead to an ad
    property double pressed: 0              // when Claude last pressed something here

    property var partner: null              // the tab next to this one, when two are shown side by side
    property bool leftHalf: false
    property bool mini: false               // its film plays in the small window
    property bool reading: false            // reader is open
    property bool readable: false           // the page has a long text
    property string language: ""            // of the page
    property var translation: null          // { state: busy, done or failed; parts, ready, problem, more }
    property int translating: 0             // goes up when an answer is no longer wanted
    property var typed: null                // a login that was sent, until the site let the person in
    property string typedName: ""
    property var offer: null                // { origin, user, pass, changed }: whether to save it

    property alias view: view
    readonly property bool beside: win.currentTab !== null && win.currentTab.partner === tab
    readonly property bool shown: front || beside
    readonly property bool front: win.currentTab === tab
    readonly property string address: certificate ? String(certificate.url) : failure ? failure.url : wanted || String(view.url)
    readonly property string internal: { const m = /^asheron:\/\/([a-z]+)/.exec(address); return m ? m[1] : "" }
    readonly property string searched: { const m = internal === "search" ? /[?&]q=([^&#]*)/.exec(address) : null; try { return m ? decodeURIComponent(m[1].replace(/\+/g, " ")) : "" } catch (e) { return "" } }     // the words on asheron://search
    readonly property string host: Core.host(address)
    readonly property bool web: host !== ""
    readonly property bool secure: address.startsWith("https://") && !badCertificate && !failure && !certificate
    readonly property bool insecure: address.startsWith("http://") && !/^http:\/\/(localhost|127\.|\[::1\])/.test(address) || badCertificate || certificate !== null
    readonly property bool shielded: { shieldFlip; return web && Core.settings.shield && Shield.on(address) }
    readonly property string title: certificate ? "Not secure" : failure ? failure.title : wanted ? savedTitle || address : view.title && view.title !== "about:blank" ? view.title : searched ? searched : internal ? "New tab" : address && address !== "about:blank" ? address.replace(/^https?:\/\/(www\.)?/, "") : "New tab"
    readonly property string icon: failure || internal ? "" : wanted ? win.siteIcon(wanted) : String(view.icon)
    readonly property bool loading: view.loading && !certificate
    readonly property bool audible: view.recentlyAudible
    readonly property bool muted: view.audioMuted
    readonly property bool sleeping: view.lifecycleState === WebEngineView.LifecycleState.Discarded

    y: 0; height: parent ? parent.height : 0
    readonly property int split: parent ? Math.round(parent.width * win.splitAt) : 0
    x: partner && !leftHalf ? split + 3 : 0
    width: !parent ? 0 : !partner ? parent.width : leftHalf ? split - 2 : parent.width - split - 3
    visible: shown

    function js(code, then) { view.runJavaScript(code, WebEngineScript.ApplicationWorld, r => { if (then) then(r) }) }
    function go(where) { wanted = ""; failure = null; crashed = false; view.url = where }
    function wake() { used = Date.now(); if (wanted) go(wanted); if (view.lifecycleState !== WebEngineView.LifecycleState.Active) view.lifecycleState = WebEngineView.LifecycleState.Active }
    function reload(fresh) { if (wanted) wake(); else if (failure) go(failure.url); else { crashed = false; if (fresh) view.reloadAndBypassCache(); else view.reload() } }
    function zoom(factor) { view.zoomFactor = Math.max(0.25, Math.min(5, factor)); if (host && !win.isPrivate) Store.setSite("zoom", host, Math.abs(factor - 1) < 0.01 ? null : view.zoomFactor) }
    readonly property var zoomSteps: [0.25, 0.33, 0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5]
    function zoomBy(d) { const z = view.zoomFactor; const n = d > 0 ? zoomSteps.find(s => s > z + 0.01) : zoomSteps.slice().reverse().find(s => s < z - 0.01); if (n) zoom(n) }
    function empty() { tools = false; view.audioMuted = true; note.stop(); view.lifecycleState = WebEngineView.LifecycleState.Discarded }     // closed, but still needed; see Main.qml
    function sleep() { if (shown || mini || wanted || audible || tools || view.loading) return; if (view.recommendedState !== WebEngineView.LifecycleState.Active) view.lifecycleState = WebEngineView.LifecycleState.Discarded }
    function answerCertificate(ok) { const c = certificate; certificate = null; if (ok) { badCertificate = true; c.acceptCertificate() } else { c.rejectCertificate(); if (view.canGoBack || String(view.url) !== "") return; win.closeTab(tid) } }
    onShownChanged: { used = Date.now(); if (shown) wake() }

    // ---- the page in the small window
    function lend(to) { if (to) { frame.takeItem(0); view.parent = to; view.anchors.fill = to } else { view.anchors.fill = undefined; frame.insertItem(0, view) } }

    // ---- reader
    readonly property string readerCss: ":host{all:initial!important;position:fixed!important;inset:0!important;z-index:2147483647!important;display:block!important}.page{position:absolute;inset:0;overflow:auto;outline:none;background:" + Theme.bg + ";color:" + Theme.fg + ";font:19px/1.65 '" + Theme.font + "',sans-serif;scrollbar-color:" + Theme.border + " transparent}article{max-width:42em;margin:0 auto;padding:56px 28px 120px;overflow-wrap:break-word}h1{font-size:2.1em;line-height:1.15;margin:0 0 .3em;font-weight:600}h2{font-size:1.4em;line-height:1.25;margin:1.8em 0 .4em}h3,h4,h5,h6{font-size:1.12em;margin:1.6em 0 .3em}p{margin:0 0 1.1em}.by{color:" + Theme.dim + ";font-size:.85em;margin-bottom:2.4em;padding-bottom:1.2em;border-bottom:2px solid " + Theme.accent + "}a{color:inherit;text-decoration-color:" + Theme.accent + ";text-underline-offset:3px}img{max-width:100%;height:auto;border-radius:6px;display:block;margin:1.6em auto}figure{margin:1.6em 0}figcaption{font-size:.8em;color:" + Theme.dim + "}blockquote{margin:1.4em 0;padding-left:1.2em;border-left:3px solid " + Theme.accent + "}pre{overflow:auto;background:" + Theme.panel + ";padding:14px;border-radius:6px;font-size:.82em;line-height:1.5}code{font-family:monospace}table{border-collapse:collapse;display:block;overflow:auto;font-size:.88em}td,th{border:1px solid " + Theme.border + ";padding:5px 10px}hr{border:0;border-top:1px solid " + Theme.border + "}mark{background:" + Theme.accent + ";color:" + Theme.onAccent + "}"
    function reader() {
        if (reading) { js("asheron.reader(null)"); reading = false; return }
        if (!web) return
        dropTranslation(true)
        js("typeof Readability === 'undefined'", missing => {
            if (missing) js(Core.inject("readability.js") + "\n;globalThis.Readability=Readability;0")
            js("asheron.reader(" + JSON.stringify({ css: readerCss }) + ")", ok => { reading = ok === true; if (!ok) win.say("There is no article on this page") })
        })
    }

    // ---- translation
    function translate() {
        if (!web || translation && translation.state === "busy") return
        const mine = ++translating
        js("asheron.read()", r => {
            const found = r ? JSON.parse(r) : null
            if (!found || !found.texts.length) { win.say("There is no text to translate"); return }
            translation = { state: "busy", parts: 0, ready: 0, problem: "", more: found.more }
            const parts = Translator.start(found.texts, Core.settings.translateTo, (list, problem) => {
                if (mine !== tab.translating) return
                if (list) js("asheron.write(" + list + ")")
                const t = Object.assign({}, translation); t.ready++; t.good = (t.good || 0) + (list ? 1 : 0); if (problem) t.problem = problem
                if (t.ready >= t.parts) t.state = t.good ? "done" : "failed"
                translation = t
            })
            translation = Object.assign({}, translation, { parts: parts })
        })
    }
    function dropTranslation(back) { translating++; if (translation && back) js("asheron.original()"); translation = null }

    // ---- logins. The helper says what happens in the page; only what comes from the page that is open now counts.
    function heard(text) {
        const m = JSON.parse(text)
        if (m.origin !== Core.origin(view.url) || failure || certificate) return
        if (m.kind === "ready") { language = m.lang; readable = m.long }
        if (!Core.settings.passwords) return
        const safe = m.origin.startsWith("https:") || /^http:\/\/(localhost|127\.|10\.|192\.168\.|\[::1\])/.test(m.origin)
        if (m.kind === "field" || m.kind === "leave") { if (safe) logins.hear(m) }
        else if (win.isPrivate || !safe) return
        else if (m.kind === "name") typedName = m.user
        else if (m.kind === "sent") { typed = Store.site("nopasswords", m.origin) ? null : { origin: m.origin, user: m.user || typedName, pass: m.pass }; tooLate.restart() }
        else if (typed && (m.kind === "gone" || m.kind === "ready" && !m.password)) {
            const t = typed; typed = null
            Vault.compare(t.origin, t.user, t.pass, how => { if (how === "new" || how === "changed") { offer = Object.assign({ changed: how === "changed" }, t); tooLate.restart() } })
        } else if (m.kind === "ready") typed = null       // asks again: the password was wrong
    }
    function keepLogin() { const o = offer; offer = null; Vault.keep(o.origin, o.user, o.pass, ok => win.say(ok ? "Password saved" : "The keyring did not take the password")) }
    Timer { id: tooLate; interval: 120000; onTriggered: { tab.typed = null; tab.offer = null } }
    QtObject { id: bridge; WebChannel.id: "asheron"; function hear(text) { tab.heard(text) } }
    function scripts() {
        const make = (name, at, world, frames) => { const s = WebEngine.script(); s.name = name; s.sourceCode = Core.inject(name); s.injectionPoint = at; s.worldId = world; s.runsOnSubFrames = frames; return s }
        const channel = WebEngine.script(); channel.name = "channel"; channel.sourceUrl = "qrc:///qtwebchannel/qwebchannel.js"; channel.injectionPoint = WebEngineScript.DocumentCreation; channel.worldId = WebEngineScript.ApplicationWorld
        const list = [channel, make("helper.js", WebEngineScript.DocumentReady, WebEngineScript.ApplicationWorld, false)]
        if (adsOut) list.push(make("youtube.js", WebEngineScript.DocumentCreation, WebEngineScript.MainWorld, true))
        view.userScripts.collection = list
    }
    readonly property bool adsOut: { shieldFlip; return Core.settings.shield && Core.settings.youtube && Shield.on("https://www.youtube.com/") }
    onAdsOutChanged: scripts()
    Component.onCompleted: scripts()

    // Hiding what is left of ads. The first pass uses the rules of the site, the second the general rules that fit the page.
    readonly property string addCss: "(css=>{if(!css||!document.documentElement)return;const s=new CSSStyleSheet();s.replaceSync(css);document.adoptedStyleSheets=[...document.adoptedStyleSheets,s]})"
    function hideAds() {
        if (!shielded || !Shield.ready) return
        const page = view.url
        const css = Shield.css(page, ""); if (css) view.runJavaScript(addCss + "(" + JSON.stringify(css) + ")", WebEngineScript.ApplicationWorld)
        view.runJavaScript("(()=>{const c=new Set,i=new Set;for(const e of document.querySelectorAll('[class],[id]')){for(const n of e.classList)c.add(n);if(e.id)i.add(e.id);if(c.size>6000)break}return JSON.stringify({classes:[...c],ids:[...i]})})()", WebEngineScript.ApplicationWorld, names => {
            if (!names || String(view.url) !== String(page)) return
            const more = Shield.css(page, names); if (more) view.runJavaScript(tab.addCss + "(" + JSON.stringify(more) + ")", WebEngineScript.ApplicationWorld)
        })
    }
    // Pop-ups. A window needs a click, and a click opens one window: Chromium uses the click up. Known ads need more than that.
    function stopsPopup(to, asked) {
        if (!Core.settings.popups || internal || win.popupsAllowed(host)) return false
        return !asked || Shield.popup(to, address)
    }
    function notePopup(to) { popups = popups.filter(p => p !== to).concat([to]).slice(-20); popupNote = true; noteGone.restart() }
    function adopted(t) { t.from = tab; t.fromPage = web ? address : ""; t.watch.start() }
    readonly property Timer watch: Timer { interval: 10000; onTriggered: tab.fromPage = "" }
    Timer { id: noteGone; interval: 12000; onTriggered: tab.popupNote = false }
    onHostChanged: { popups = []; popupNote = false }

    Timer { id: late; interval: 1800; onTriggered: tab.hideAds() }

    // Addresses change without loading on many sites, and titles come later: write down what has settled.
    property string noted: ""
    Timer { id: note; interval: 500; onTriggered: {
        if (tab.win.isPrivate || !tab.web || tab.failure || tab.certificate || tab.wanted) return
        const u = String(view.url)
        if (u !== tab.noted) { tab.noted = u; Store.visit(view.url, view.title) } else Store.setTitle(view.url, view.title)
        tab.win.app.saveSoon()
    } }
    Connections { target: Shield; function onBlocked(host) { if (host === tab.host) tab.blocked++ } function onReadyChanged() { if (tab.shown) tab.hideAds() } }
    Connections { target: Theme; function onChanged() { if (tab.internal && !tab.wanted) view.reload() } }
    Connections { target: Core; function onSettingsChanged() { tab.shieldFlip = !tab.shieldFlip } }

    SplitView {
        id: frame
        anchors.fill: parent
        handle: Rectangle { implicitWidth: 5; color: SplitHandle.hovered || SplitHandle.pressed ? Theme.accent : Theme.border }
        WebEngineView {
            id: view
            SplitView.fillWidth: true; SplitView.minimumWidth: 200
            profile: tab.win.profile
            webChannel: WebChannel { registeredObjects: [bridge] }
            webChannelWorld: WebEngineScript.ApplicationWorld
            onActiveFocusChanged: if (activeFocus && tab.beside) tab.win.activateId(tab.tid)
            backgroundColor: tab.internal || tab.wanted ? Theme.bg : "white"
            settings {
                pluginsEnabled: true; pdfViewerEnabled: true
                fullScreenSupportEnabled: true; screenCaptureEnabled: true
                scrollAnimatorEnabled: true
                errorPageEnabled: false
                focusOnNavigationEnabled: false
                dnsPrefetchEnabled: true
                forceDarkMode: Core.settings.forceDark && !tab.internal
                playbackRequiresUserGesture: false
                allowWindowActivationFromJavaScript: false
                touchIconsEnabled: false
            }
            onUrlChanged: { tab.blocked = 0; note.restart(); tab.shieldFlip = !tab.shieldFlip
                const z = tab.host ? Number(Store.site("zoom", tab.host)) : 0; const f = z > 0 ? z : 1; if (Math.abs(zoomFactor - f) > 0.001) zoomFactor = f
                tab.hideAds() }
            onTitleChanged: note.restart()
            onLoadingChanged: info => {
                if (info.status === WebEngineView.LoadStartedStatus) { tab.failure = null; tab.crashed = false; tab.reading = false; tab.readable = false; tab.language = ""; tab.dropTranslation(); logins.visible = false; if (tab.mini) tab.win.app.mini.give(false, true); tab.badCertificate = tab.badCertificate && Core.host(info.url) === tab.host; tab.win.dropQuestions(tab) }
                else if (info.status === WebEngineView.LoadSucceededStatus || info.status === WebEngineView.LoadFailedStatus && info.errorCode > 0) { /* a 404 brings a page of its own */ note.restart(); tab.hideAds(); late.restart() }
                else if (info.status === WebEngineView.LoadFailedStatus) tab.failure = tab.explain(info)
            }
            onNewWindowRequested: request => {
                const asked = request.userInitiated || Date.now() - tab.pressed < 1000
                tab.pressed = 0
                if (tab.stopsPopup(request.requestedUrl, asked)) { tab.notePopup(String(request.requestedUrl)); return }
                if (tab.win.isApp && request.destination !== WebEngineNewWindowRequest.InNewWindow) { const w = tab.win.app.front(tab.win.isPrivate) || tab.win.app.openWindow(tab.win.isPrivate); w.newTab("", { adopt: request, opener: tab }); w.raise(); w.requestActivate() }
                else if (request.destination === WebEngineNewWindowRequest.InNewWindow) { const w = tab.win.app.openWindow(tab.win.isPrivate, [{ url: "" }]); w.currentTab.wanted = ""; tab.adopted(w.currentTab); w.currentTab.view.acceptAsNewWindow(request) }
                else tab.win.newTab("", { adopt: request, opener: tab, at: tab.win.indexOf(tab.tid) + 1, back: request.destination === WebEngineNewWindowRequest.InNewBackgroundTab })
            }
            onNavigationRequested: request => {
                const words = tab.internal && request.isMainFrame ? /^asheron:\/\/(?:home|private|search)\/search\?q=([^&#]*)/.exec(String(request.url)) : null
                if (words) {        // the search field of our own pages: opened as if typed in the address bar, so that it may also be an address
                    request.reject()
                    const text = decodeURIComponent(words[1].replace(/\+/g, " ")); if (text.trim()) Qt.callLater(tab.go, Core.resolve(text))
                    return
                }
                // a new window that is sent on to an ad
                if (!tab.fromPage || !request.isMainFrame || request.navigationType === WebEngineNavigationRequest.TypedNavigation) return
                if (!tab.from || tab.from.host !== Core.host(tab.fromPage) || !tab.from.stopsPopup(request.url, true)) return
                request.reject()
                tab.fromPage = ""; tab.from.notePopup(String(request.url))
                Qt.callLater(tab.win.closeTab, tab.tid)
            }
            onWindowCloseRequested: tab.win.closeTab(tab.tid)
            onLinkHovered: url => tab.win.linkHint = url
            onContextMenuRequested: request => { request.accepted = true; tab.win.pageMenu(tab, request) }
            onPermissionRequested: p => tab.win.ask(tab, p)
            onFullScreenRequested: request => { request.accept(); tab.win.pageFullScreen(request.toggleOn, tab) }
            onRenderProcessTerminated: status => { if (status !== WebEngineView.NormalTerminationStatus) tab.crashed = true }
            onCertificateError: error => { if (!error.isMainFrame || !error.overridable) { error.rejectCertificate(); return } error.defer(); tab.certificate = error }
            onDesktopMediaRequested: request => tab.win.chooseScreen(request)
            onPrintRequested: tab.win.savePdf(tab)
            onPdfPrintingFinished: (path, ok) => tab.win.say(ok ? "Saved as " + path : "The page could not be saved as PDF")
            onFindTextFinished: result => tab.win.findResult(result)
            onRegisterProtocolHandlerRequested: request => request.reject()
            onFileSystemAccessRequested: request => { if (tab.front) request.accept(); else request.reject() }
        }
        Loader {
            active: tab.tools; visible: active
            SplitView.preferredWidth: Math.max(420, tab.width * 0.4); SplitView.minimumWidth: 300
            sourceComponent: WebEngineView { profile: tab.win.profile; inspectedView: view; onWindowCloseRequested: tab.tools = false; onNewWindowRequested: r => tab.win.newTab(r.requestedUrl, { front: true }) }
        }
    }

    LoginPanel { id: logins; tab: tab; z: 2 }
    Rectangle { visible: tab.partner !== null && tab.front; z: 3; width: parent.width; height: 2; color: tab.win.isPrivate ? Theme.fg : Theme.accent }     // the half that keys go to
    Rectangle {
        visible: tab.mini; anchors.fill: parent; color: Theme.bg
        Column { anchors.centerIn: parent; spacing: 14
            Words { text: "The video plays in the small window"; size: 18; anchors.horizontalCenter: parent.horizontalCenter }
            PlateButton { text: "Bring it back"; main: true; anchors.horizontalCenter: parent.horizontalCenter; onClicked: tab.win.app.mini.give(true) } }
    }

    function explain(info) {
        const url = String(info.url), host = Core.host(info.url) || url, c = info.errorCode
        const t = { [-105]: ["Site not found", "There is no server called " + host + ". Check the address for typing mistakes."], [-137]: ["Site not found", "There is no server called " + host + ". Check the address for typing mistakes."],
            [-106]: ["You are offline", "This computer has no internet connection right now."], [-102]: ["Connection refused", host + " is there, but does not answer on this address."],
            [-118]: ["No answer", host + " took too long to respond."], [-7]: ["No answer", host + " took too long to respond."], [-109]: ["Site not reachable", host + " cannot be reached from this network."],
            [-6]: ["File not found", "There is no file at this address."], [-310]: ["Too many redirects", host + " keeps sending the page to another address. Clearing its cookies may help."],
            [-101]: ["Connection lost", host + " closed the connection."], [-100]: ["Connection lost", host + " closed the connection."], [-324]: ["Empty answer", host + " sent nothing back."] }[c]
            || (c <= -200 && c > -300 ? ["Not secure", host + " could not prove who it is, so AsheronWeb did not open it."] : ["Page did not load", "The connection to " + host + " failed."])
        const plain = url.startsWith("https://") && (c === -102 || c === -118 || c === -107 || c === -101 || c === -100)
        return { title: t[0], text: t[1], url: url, code: info.errorString, plain: plain ? url.replace(/^https/, "http") : "" }
    }
    Rectangle {
        anchors.fill: parent; color: Theme.bg
        visible: tab.failure !== null || tab.certificate !== null || tab.crashed
        MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: e => e.accepted = true }
        Column {
            width: Math.min(620, parent.width - 60); anchors.horizontalCenter: parent.horizontalCenter; y: parent.height * 0.2; spacing: 14
            Rectangle { color: Theme.accent; width: tag.implicitWidth + 24; height: tag.implicitHeight + 6; radius: 3
                Words { id: tag; anchors.centerIn: parent; text: tab.certificate ? "NOT SECURE" : tab.crashed ? "SIGNAL LOST" : "NO SIGNAL"; color: Theme.onAccent; font.weight: Font.DemiBold; elide: Text.ElideNone } }
            Words { width: parent.width; size: 34; font.weight: Font.DemiBold; wrapMode: Text.Wrap; text: tab.certificate ? "This may not be the real " + tab.host : tab.crashed ? "This page stopped working" : tab.failure ? tab.failure.title : "" }
            Words { width: parent.width; size: 16; wrapMode: Text.Wrap; elide: Text.ElideNone; lineHeight: 1.3
                text: tab.certificate ? "The site's certificate could not be verified. Someone may be trying to read what you send, such as passwords. Only continue if you know why this happens, for example on your own router." : tab.crashed ? "The page crashed or used too much memory. Reloading usually helps." : tab.failure ? tab.failure.text : "" }
            Words { width: parent.width; color: Theme.dim; wrapMode: Text.WrapAnywhere; maximumLineCount: 3; text: tab.certificate ? tab.certificate.description : tab.failure ? tab.failure.code : "" }
            Row {
                spacing: 10; topPadding: 8
                PlateButton { main: true; text: tab.certificate ? "Go back" : "Reload"; onClicked: tab.certificate ? tab.answerCertificate(false) : tab.reload() }
                PlateButton { visible: tab.certificate !== null; text: "Continue anyway"; onClicked: tab.answerCertificate(true) }
                PlateButton { visible: tab.failure !== null && tab.failure.plain !== ""; text: "Try without encryption"; onClicked: tab.go(tab.failure.plain) }
            }
        }
    }
}
