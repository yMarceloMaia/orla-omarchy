import QtQuick
import Quickshell.Io
import "../../components"

Item {
    id: service
    required property var host
    property int count: -1
    property var rows: []
    property int panels: 0
    property string error: ""
    readonly property bool busy: operation.running
    readonly property bool loading: reader.running
    signal failed(var owner)
    property var requester: null

    function run(args, owner) {
        if (busy) return;
        requester = owner;
        error = "";
        operation.command = ["gio", "trash", ...args];
        operation.running = true;
    }
    function refresh() {
        if (reader.running || busy) {
            debounce.restart();
            return;
        }
        reader.command = ["/usr/bin/python3", decodeURIComponent(Qt.resolvedUrl("read.py").toString().slice(7)), panels ? "list" : "count"];
        reader.running = true;
    }
    Component.onCompleted: refresh()
    onPanelsChanged: {
        if (!panels) rows = [];
        refresh();
    }
    Timer { id: debounce; interval: 250; onTriggered: service.refresh() }
    Process {
        running: true
        command: ["stdbuf", "-oL", "gio", "monitor", "-d", "trash:///"]
        stdout: SplitParser { onRead: debounce.restart() }
    }
    Process {
        id: reader
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim()) return;
                const data = JSON.parse(text);
                service.count = data.count;
                service.rows = service.panels ? data.rows ?? [] : [];
            }
        }
        onExited: code => {
            if (code !== 0) {
                service.count = -1;
                service.rows = [];
            }
        }
    }
    Process {
        id: operation
        stderr: StdioCollector { id: errors }
        onExited: code => {
            if (code !== 0) {
                service.error = errors.text.trim() || Tr.t("Trash operation failed.");
                service.failed(service.requester);
            }
            service.requester = null;
            debounce.restart();
        }
    }
}
