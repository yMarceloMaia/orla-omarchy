import QtQuick
import Quickshell.Io

Item {
    id: service
    required property var host
    property string workspace: ""
    property var tasks: []
    property bool loaded: false
    property bool limited: false
    property string error: ""
    readonly property bool busy: reader.running

    function refresh() {
        if (!reader.running)
            reader.running = true;
    }

    Component.onCompleted: refresh()

    Process {
        id: reader
        command: ["python3", decodeURIComponent(Qt.resolvedUrl("clickup.py").toString().slice(7))]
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
}
