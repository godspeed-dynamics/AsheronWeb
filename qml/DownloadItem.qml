import QtQuick
import QtWebEngine

QtObject {
    id: d
    property var request
    property bool isPrivate
    readonly property string name: request.downloadFileName
    readonly property string path: request.downloadDirectory + "/" + request.downloadFileName
    readonly property bool running: request.state === WebEngineDownloadRequest.DownloadInProgress
    readonly property bool done: request.state === WebEngineDownloadRequest.DownloadCompleted
    readonly property real part: request.totalBytes > 0 ? request.receivedBytes / request.totalBytes : 0
    property real speed: 0
    property real before: 0
    property Timer meter: Timer { interval: 1000; repeat: true; running: d.running && !d.request.isPaused; onTriggered: { d.speed = d.speed * 0.5 + (d.request.receivedBytes - d.before) * 0.5; d.before = d.request.receivedBytes } }
    function size(n) { const u = ["B", "KB", "MB", "GB"]; let i = 0; while (n >= 1000 && i < 3) { n /= 1000; i++ } return n.toFixed(i && n < 100 ? 1 : 0) + " " + u[i] }
    readonly property string about: done ? size(request.receivedBytes)
        : running ? (request.isPaused ? "Paused, " : "") + size(request.receivedBytes) + (request.totalBytes > 0 ? " of " + size(request.totalBytes) : "") + (request.isPaused ? "" : ", " + size(speed) + "/s")
        : request.state === WebEngineDownloadRequest.DownloadCancelled ? "Cancelled" : "Failed: " + request.interruptReasonString
}
