import QtQuick
import Quickshell.Io

Item {
    id: service
    required property var host
    readonly property string script: decodeURIComponent(Qt.resolvedUrl("clickup.py").toString().slice(7))
    property string workspace: ""
    property var tasks: []
    property var following: []
    property bool loaded: false
    property bool limited: false
    property bool followingLimited: false
    property string error: ""
    readonly property bool busy: reader.running
    readonly property bool followingBusy: followReader.running
    // Comments and time in status, loaded per task when its card is expanded.
    property var details: ({})
    property var detailQueue: []

    function refresh() {
        if (!reader.running) {
            details = {};
            reader.running = true;
        }
        if (!followReader.running)
            followReader.running = true;
    }

    function loadDetails(id) {
        if (details[id] || detailQueue.includes(id) || (detailReader.running && detailReader.taskId === id))
            return;
        detailQueue = detailQueue.concat([id]);
        nextDetails();
    }

    function nextDetails() {
        if (detailReader.running || !detailQueue.length)
            return;
        detailReader.taskId = detailQueue[0];
        detailQueue = detailQueue.slice(1);
        detailReader.command = ["python3", script, "details", detailReader.taskId];
        detailReader.running = true;
    }

    function storeDetails(id, value) {
        const next = Object.assign({}, details);
        next[id] = value;
        details = next;
    }

    Component.onCompleted: refresh()

    Process {
        id: reader
        command: ["python3", service.script]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    service.error = result.error || "";
                    if (Array.isArray(result.tasks)) {
                        service.workspace = result.workspace;
                        service.tasks = result.tasks;
                        service.limited = !!result.limited;
                        service.loaded = true;
                    } else if (!service.error) {
                        service.error = "network";
                    }
                } catch (_) {
                    service.error = "network";
                }
            }
        }
        onExited: code => {
            if (code !== 0)
                service.error = "network";
        }
    }

    Process {
        id: followReader
        command: ["python3", service.script, "following"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    if (Array.isArray(result.following)) {
                        service.following = result.following;
                        service.followingLimited = !!result.followingLimited;
                    }
                } catch (_) {}
            }
        }
    }

    Process {
        id: detailReader
        property string taskId: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let result;
                try {
                    result = JSON.parse(text);
                } catch (_) {
                    result = {error: "network"};
                }
                service.storeDetails(detailReader.taskId, result);
            }
        }
        onExited: code => {
            if (code !== 0 && !service.details[taskId])
                service.storeDetails(taskId, {error: "network"});
            Qt.callLater(service.nextDetails);
        }
    }
}
