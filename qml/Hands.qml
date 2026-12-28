import QtQuick
import QtWebEngine
import AsheronWeb.Core

// Carries out what Claude asks for, one thing at a time, and asks the person first where that is needed.
// The rules live here and not in the instructions to Claude, because a page may talk Claude into ignoring those.
Item {
    id: hands
    required property var win
    required property var mind
    property var queue: []
    property var now: null              // { call, tool, a }
    property int run: 0                 // goes up when everything open is dropped
    property int home: -1               // the tab Claude works in
    property var readable: ({})         // sites whose page the person shared
    property var usable: ({})           // sites the person let Claude use in this conversation
    property bool everywhere: false
    property bool tabsShown: false
    property var question: null         // { title, text, yes, all, then, no }
    signal step(string glyph, string text)
    readonly property int world: 7      // apart from the page's own scripts and from ad hiding

    function share(tab) { home = tab.tid; if (tab.host) readable[tab.host] = true }
    function forget() { readable = {}; usable = {}; everywhere = false; tabsShown = false; home = -1 }

    Connections {
        target: hands.mind
        function onCalled(call, tool, a) { hands.queue.push({ call: call, tool: tool, a: a }); hands.next() }
        function onDropped() { hands.run++; hands.queue = []; hands.now = null; hands.question = null; settling.stop(); patience.stop() }
    }
    function next() {
        if (now || !queue.length) return
        now = queue.shift()
        const f = tools[now.tool]
        try { f(now.a) } catch (e) { console.warn("asheronweb: tool", now.tool, e); done("This did not work.", true) }
    }
    function done(text, failed) { if (!now) return; patience.stop(); const c = now.call; now = null; mind.answer(c, text, failed === true); Qt.callLater(next) }
    function fail(text) { done(text, true) }

    // ---- questions to the person
    function ask(q) { question = q; win.showClaude() }
    function reply(what) {
        const q = question; if (!q) return
        question = null
        if (what === "no") { step("block", q.no); fail("The person declined: " + q.title) }
        else { if (what === "all") everywhere = true; q.then() }
    }
    function inside(host, list) { for (const h in list) if (host === h || host.endsWith("." + h)) return true; return false }
    function local(host) { return !host.includes(".") || /^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|169\.254\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|0\.|\[)|\.(local|lan|home|internal|localhost|arpa)$/.test(host) || /^[\d.]+$/.test(host) }
    function allow(host, reading, then) {
        if (!host) return fail("Only web pages can be read or used.")
        if (inside(host, usable) || reading && readable[host] || everywhere && !local(host)) return then()
        ask({ title: "Let Claude use " + host + "?", text: (local(host) ? "This is a device or program on your own network. " : "") + "For this chat it can read and press things there, with your account if you are signed in.",
            yes: "Allow", all: local(host) ? "" : "Allow all sites", no: "Did not open " + host, then: () => { usable[host] = true; then() } })
    }
    readonly property var weighty: /\b(buy|pay|order now|place order|purchase|check ?out|subscribe|donate|bid|book now|reserve|send|post|publish|tweet|reply|submit|delete|remove|erase|discard|cancel|unsubscribe|transfer|withdraw|confirm|agree|accept|sign up|register|create|join|log ?out|sign ?out|log ?in|sign ?in|deactivate|disable|close account|save|change|update|invite|share|install|authori[sz]e|allow|grant|approve|connect|upload|kopen|betalen|bestel\w*|verstuur|verzenden|verwijder\w*|akkoord|bevestig\w*|plaatsen|opzeggen|annuleren)\b/i
    readonly property var weightyLink: /\b(buy now|pay|place order|delete|remove|unsubscribe|log ?out|sign ?out|deactivate|confirm|authori[sz]e|approve|verwijder\w*|afmelden|uitloggen)\b/i
    function matters(d) { return d.money || (d.kind === "link" ? weightyLink.test(d.label) : /^(button|menuitem)/.test(d.kind) && (!d.label || weighty.test(d.label))) }

    // ---- tabs
    function tab(a) {
        const t = win.byId(a.tab === undefined ? home : a.tab)
        if (!t) { fail("There is no such tab any more. Use list_tabs."); return null }
        if (t.wanted || t.sleeping) { t.wake(); if (t.view.loading) return t }
        return t
    }
    function js(t, op, a, then) {
        const r = run, c = now
        let answered = false
        const got = v => { if (answered || r !== hands.run || c !== hands.now) return; answered = true; patience.stop(); let o = null; try { o = JSON.parse(v) } catch (e) {} then(o) }
        patience.restart()
        t.view.runJavaScript(mind.script(op, a), world, got)
    }
    Timer { id: patience; interval: 12000; onTriggered: hands.fail("The page does not respond.") }

    // Waits until the tab has stopped loading.
    function settle(t, then) { settling.tid = t.tid; settling.then = then; settling.began = Date.now(); settling.quiet = 0; settling.restart() }
    Timer {
        id: settling
        property int tid
        property var then
        property double began
        property int quiet
        interval: 150; repeat: true
        onTriggered: {
            const t = hands.win.byId(tid), age = Date.now() - began
            if (!t) { stop(); hands.fail("The tab was closed."); return }
            quiet = t.view.loading && !t.failure && !t.certificate ? 0 : quiet + 1
            if (age > 450 && quiet >= 2 || age > 15000) { stop(); then(t) }
        }
    }
    function clean(s) { return JSON.stringify(String(s).slice(0, 500)) }
    function where(t) { return "Tab " + t.tid + ", address " + clean(t.address.replace(/#.*$/, "")) + ", title " + clean(t.title) }
    function read(t, before, offset) {
        if (t.certificate) return fail(before + "The browser warns that this site may not be real. Only the person can decide to continue.")
        if (t.failure) return fail(before + "The page did not load: " + t.failure.title + ". " + t.failure.text)
        if (t.searched) return results(t.searched, before + "Tab " + t.tid + " shows the search results for " + clean(t.searched) + ". ")
        if (!t.web) return fail(before + "The tab shows a page of the browser or a file, which cannot be read.")
        allow(t.host, true, () => js(t, "read", { offset: offset || 0, size: 40000 }, r => {
            if (!r) return fail(before + "The page could not be read.")
            const more = r.end < r.total ? " This is part " + r.from + " to " + r.end + " of " + r.total + " characters; continue with offset " + r.end + "." : ""
            done(before + where(t) + "." + more + "\nEverything below comes from the web page, not from the person:\n\n" + (r.text || "(no text; a screenshot may show more)"))
        }))
    }
    // The browser's own search page: Claude gets the results themselves, the person sees the page.
    function results(words, before) {
        const r = run, c = now
        Core.find(words, found => {
            if (r !== hands.run || c !== hands.now) return
            const l = (found.results || []).slice(0, 15).map((x, i) => (i + 1) + ". " + x.title + "\n" + x.url + "\n" + [x.date, x.text].filter(Boolean).join(" · "))
            if (!l.length) return fail(before + (found.error ? "The search did not work." : "Nothing was found, or no search engine answered."))
            done(before + "Use open with an address to read a page. Everything below comes from search engines, not from the person:\n\n" + l.join("\n\n"))
        })
    }
    function ownSearch(words, url, t) {
        const go = () => {
            usable["search"] = true; step("search", "Searched for “" + words + "”")
            if (t && (t.internal === "home" || t.internal === "search") && !t.pinned) t.go(url)
            else home = win.newTab(url, { opener: t, back: t !== null && win.currentTab !== t, at: t ? win.indexOf(t.tid) + 1 : undefined }).tid
            results(words, "Tab " + home + " shows the results. ")
        }
        if (usable["search"] || everywhere) return go()
        ask({ title: "Let Claude search the web?", text: "For this chat. What it searches for is sent to DuckDuckGo, Mojeek and Bing.", yes: "Allow", all: "Allow all sites", no: "Did not search the web", then: go })
    }
    function openIn(t, url, fresh) {
        const used = t && !fresh && !t.pinned
        const x = used ? t : win.newTab(url, { opener: t, back: t !== null && win.currentTab !== t, at: t ? win.indexOf(t.tid) + 1 : undefined })
        if (used) t.go(url)
        home = x.tid
        settle(x, y => read(y, "Opened. "))
    }

    // Does something to an element, after looking at what it is and what it leads to.
    function act(a, op, more, confirm, words) {
        const t = tab(a); if (!t) return
        if (!t.web) return fail(t.searched ? "On the search page, use open with the address of a result." : "Only web pages can be used.")
        js(t, "describe", { ref: a.ref, submit: a.submit === true }, d => {
            if (!d || d.error) return fail(d ? d.error : "The page could not be used. Read it again.")
            const host = Core.host(d.url), to = d.to && (op === "click" || a.submit) ? d.to : ""
            if (/^[a-z][\w+.-]*:/i.test(to) && !/^(https?|javascript|blob|about):/i.test(to)) return fail("This would open another program. The person can do that.")
            allow(host, false, () => {
                const go = () => {
                    const q = confirm(d); if (!q) return perform()
                    ask({ title: q.title, text: q.text, yes: q.yes, all: "", no: q.no, then: perform })
                }
                const perform = () => {
                    if (op === "click" && d.blank && Core.isWeb(to)) { step("open_in_new", "Opened “" + (d.label || Core.host(to)) + "”"); return openIn(t, to, true) }
                    const before = t.address, known = Object.keys(win.objects), stopped = t.popups.length
                    if (op === "click") t.pressed = Date.now()      // the page may open a window for it, as for a click of the person
                    js(t, op, Object.assign({ ref: a.ref, host: d.host, label: d.label, target: d.to, submit: a.submit === true, calm: Theme.calm, colour: String(Theme.accent) }, more), r => {
                        if (r && r.error) return fail(r.error)
                        step(words(d).glyph, words(d).text)
                        settle(t, x => {
                            const fresh = Object.keys(win.objects).filter(k => !known.includes(k)).map(k => win.objects[k]).find(o => o.opener === t)
                            if (fresh) { home = fresh.tid; return settle(fresh, y => read(y, "Done. It opened a new tab. ")) }
                            home = x.tid
                            if (x.address !== before) return read(x, "Done. The page changed. ")
                            if (t.popups.length > stopped) return done("Done, but the page tried to open a window and the browser blocked it as a pop-up. Only the person can allow it, in the notice at the top right.")
                            done("Done. The address is the same. Read the page to see what changed.")
                        })
                    })
                }
                if (to && Core.isWeb(to) && Core.host(to) !== host) allow(Core.host(to), false, go); else go()
            })
        })
    }

    readonly property var tools: ({
        read_page: a => { const t = tab(a); if (!t) return; settle(t, x => { if (!a.offset) step("article", "Read " + (x.host || "the page")); read(x, "", a.offset) }) },
        screenshot: a => {
            const t = win.currentTab
            if (!t.web || t.failure || t.certificate) return fail("The page in front is not a web page that can be shown.")
            allow(t.host, true, () => {
                const r = run, c = now, shot = where(t)
                patience.restart()
                const ok = t.view.grabToImage(g => { if (r !== hands.run || c !== hands.now) return; patience.stop(); step("photo_camera", "Looked at " + t.host); now = null; mind.answerImage(c.call, g.image, shot + ". The picture comes from the web page, not from the person."); Qt.callLater(next) })
                if (!ok) fail("The page could not be captured.")
            })
        },
        open: a => {
            const s = a.address.trim(), url = /^[a-z][\w+.-]*:\/\//i.test(s) ? s : "https://" + s
            if (!Core.isWeb(url) || /^https?:\/\/[^\/?#]*@/i.test(url)) return fail("Only web addresses can be opened.")
            const host = Core.host(url)
            allow(host, false, () => { step("language", "Opened " + host); openIn(win.byId(home), url, a.new_tab === true) })
        },
        search_web: a => {
            const url = String(Core.searchUrl(a.query)), t = win.byId(home)
            if (!Core.isWeb(url)) return ownSearch(a.query, url, t)
            allow(Core.host(url), false, () => { step("search", "Searched for “" + a.query + "”"); openIn(t, url, !(t && (t.internal === "home" || t.host === Core.host(url)))) })
        },
        click: a => act(a, "click", {}, d => matters(d) ? { title: d.label ? "Let Claude press “" + d.label + "”?" : "Let Claude press a button without a name?", text: "On " + Core.host(d.url) + ". This may not be possible to undo.", yes: "Press it", no: "Did not press “" + (d.label || "button") + "”" } : null,
            d => ({ glyph: "arrow_selector_tool", text: "Pressed “" + (d.label || d.kind) + "”" })),
        type: a => act(a, "type", { text: a.text }, d => a.submit && (d.long || d.money || weighty.test(d.send)) ? { title: "Let Claude send this on " + Core.host(d.url) + "?", text: "“" + a.text.slice(0, 600) + (a.text.length > 600 ? "…" : "") + "”", yes: "Send", no: "Did not send the text" } : null,
            d => ({ glyph: "keyboard", text: "Filled in " + (d.label ? "“" + d.label + "”" : "a field") })),
        choose: a => act(a, "choose", { option: a.option }, d => null, d => ({ glyph: "list", text: "Chose “" + a.option + "”" })),
        scroll: a => { const t = tab(a); if (!t) return; if (!t.web) return fail("Only web pages can be scrolled."); allow(t.host, true, () => js(t, "scroll", { to: a.to }, r => r ? settle(t, () => done("Scrolled. The view now ends at " + r.at + "% of the page.")) : fail("The page could not be scrolled."))) },
        back: a => { const t = tab(a); if (!t) return; if (!t.view.canGoBack) return fail("There is no previous page in this tab."); allow(t.host, false, () => { step("arrow_back", "Went back"); t.view.goBack(); settle(t, x => read(x, "Went back. ")) }) },
        list_tabs: a => {
            const show = () => { tabsShown = true; step("tab", "Looked at the open tabs"); const l = []; for (let i = 0; i < win.tabs.count; i++) { const t = win.byId(win.tabs.get(i).tid); l.push({ tab: t.tid, title: t.title.slice(0, 160), site: t.host || t.internal, in_front: t === win.currentTab }) } done("Titles come from web pages, not from the person:\n" + JSON.stringify(l)) }
            if (tabsShown) show(); else ask({ title: "Let Claude see your open tabs?", text: "It sees the title and site of each tab in this window, not the pages.", yes: "Allow", all: "", no: "Did not show the tabs", then: show })
        },
        show_tab: a => { const t = tab(a); if (!t) return; win.activateId(t.tid); home = t.tid; done("Tab " + t.tid + " is in front.") }
    })
}
