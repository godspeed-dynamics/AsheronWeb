import QtQuick
import QtQuick.Dialogs
import AsheronWeb.Core

// All windows, and what they share.
Item {
    id: app
    property bool startPrivate: false
    property var startWith: []
    property var windows: []
    property var downloads: []              // newest first; DownloadItem objects
    property bool quitting: false

    Component { id: windowMaker; BrowserWindow {} }
    Component { id: downloadMaker; DownloadItem {} }

    function openWindow(isPrivate, tabs, current) {
        const w = windowMaker.createObject(null, { app: app, isPrivate: isPrivate })
        windows = windows.concat([w])
        if (tabs && tabs.length) { for (const t of tabs) w.newTab(t.url, { pinned: t.pinned === true, title: t.title || "", later: true }); w.activate(Math.max(0, Math.min(current || 0, tabs.length - 1))) }
        else w.newTab(isPrivate ? "asheron://home" : Core.settings.home)
        w.show()
        return w
    }
    function closed(w) {
        const last = windows.length === 1
        if (!last || w.isPrivate) { windows = windows.filter(x => x !== w); save() }     // the last window stays in the session
        else { save(); quitting = true; windows = [] }
        retire(w)
        if (w.isPrivate && !windows.some(x => x.isPrivate)) privateGone.start()
        if (last) Qt.quit()
    }
    Timer { id: privateGone; interval: 1500; onTriggered: if (!app.windows.some(x => x.isPrivate)) Core.closePrivate() }
    // Qt WebEngine 6.140.1 crashes when a page goes away while a tab that it opened is still there. Such a page is emptied and kept until then.
    property var retired: []                // closed tabs and windows
    function retire(x) {
        retired = retired.concat([x])
        tidy()
        if (retired.includes(x) && x.empty) x.empty()
    }
    function tidy() {
        const tabs = () => windows.concat(retired.filter(r => r.objects)).reduce((l, w) => l.concat(Object.values(w.objects)), []).concat(retired.filter(r => !r.objects))
        for (let gone = true; gone;) {
            const all = tabs()
            const x = retired.find(r => r.objects ? !all.some(t => t.win !== r && t.from && t.from.win === r) : !all.some(t => t.from === r))
            gone = x !== undefined
            if (!gone) return
            retired = retired.filter(r => r !== x && r.win !== x)
            x.destroy(x.objects ? 200 : 50)
        }
    }
    function save() { if (quitting) return; const list = windows.filter(w => !w.isPrivate).map(w => w.state()).filter(s => s.tabs.length); if (list.length) Store.saveSession(list) }
    function saveSoon() { saver.restart() }
    Timer { id: saver; interval: 1200; onTriggered: app.save() }

    function front(isPrivate) { const l = windows.filter(w => w.isPrivate === isPrivate); return l.find(w => w.active) || l[l.length - 1] || null }
    function open(isPrivate, addresses) {
        let w = addresses.length ? front(isPrivate) : null
        const tabs = addresses.map(a => ({ url: Core.resolve(a) }))
        if (w) for (const t of tabs) w.newTab(t.url, { front: true })
        else w = openWindow(isPrivate, tabs, tabs.length - 1)
        w.raise(); w.requestActivate()
    }
    function say(text) { const w = windows.find(x => x.active) || windows[windows.length - 1]; if (w) w.say(text) }

    function download(request, isPrivate) {
        const folder = Core.downloadFolder()
        request.downloadDirectory = folder
        request.downloadFileName = Core.freeName(folder, request.suggestedFileName)
        request.accept()
        downloads = [downloadMaker.createObject(app, { request: request, isPrivate: isPrivate })].concat(downloads)
        const w = front(isPrivate); if (w) w.showDownloads()
    }
    function removeDownload(d) { downloads = downloads.filter(x => x !== d); d.destroy() }

    Connections { target: Core.profile; function onDownloadRequested(d) { app.download(d, false) } }
    Connections {
        target: Core
        function onOpenRequested(isPrivate, addresses) { app.open(isPrivate, addresses) }
        function onNotice(text) { app.say(text) }
        function onChooseFolder() { folders.open() }
    }
    FolderDialog {
        id: folders
        title: "Choose a folder for downloads"
        onAccepted: { const path = Core.localPath(selectedFolder); if (Core.set("downloads", path)) app.say("Downloads now go to " + path) }
    }

    Component.onCompleted: {
        const before = Core.settings.restore && !startPrivate ? Store.session() : []
        for (const w of before) openWindow(false, w.tabs, w.current)
        if (!windows.length || startWith.length) open(startPrivate, startWith)
    }
}
