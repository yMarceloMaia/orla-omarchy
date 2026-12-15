import QtQuick
import Quickshell.Io

Item {
    id: service
    required property var host
    property var rows: []
    property bool projectMetrics: false
    onProjectMetricsChanged: if (projectMetrics && online) refresh()
    property int panels: 0
    property bool online: false
    property string error: ""
    property string message: ""
    readonly property bool busy: scan.running || action.running
    readonly property bool busyAction: action.running
    readonly property string script: decodeURIComponent(Qt.resolvedUrl("manager.py").toString().slice(7))
    property bool locked: false
    function refresh() {
        if (scan.running) { pending = true; return }
        scan.command = ["python3", script, (panels || projectMetrics) ? "detail" : "summary"]
        scan.running = true
    }
    property bool pending: false
    onPanelsChanged: if (panels > 0) refresh()
    function run(op, cid) {
        if (action.running) return
        message = ""
        action.command = ["python3", script, op, cid]
        action.running = true
    }
    Process {
        id: scan
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim()) return
                const data = JSON.parse(text)
                service.locked = data.locked === true
                service.online = !data.error
                service.error = service.locked ? "" : data.error || data.warning || ""
                service.rows = data.rows || []
            }
        }
        onExited: if (service.pending) { service.pending = false; Qt.callLater(service.refresh) }
    }
    Process {
        id: action
        onExited: code => { if (code !== 0) service.message = "Operation canceled or unauthorized." }
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim()) return
                const result = JSON.parse(text)
                service.message = result.error || result.message || ""
                service.refresh()
            }
        }
    }
    Timer {
        interval: service.panels || (service.projectMetrics && service.online) ? 5000 : 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: service.refresh()
    }
}
