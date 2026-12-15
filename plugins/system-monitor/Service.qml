import QtQuick
import Quickshell.Io

Item {
    id: service
    required property var host
    property var sample: null

    property bool useNative: true
    readonly property string samplerPath: decodeURIComponent(Qt.resolvedUrl("sampler").toString().slice(7))

    Process {
        id: sampler
        // exec replaces the shell. Keep the Python implementation for source-only installs.
        command: service.useNative
            ? ["sh", "-c", 'if [ -x "$1-native" ]; then exec "$1-native"; fi; exec python3 "$1.py"', "orla", service.samplerPath]
            : ["python3", service.samplerPath + ".py"]
        stdout: SplitParser {
            onRead: line => service.sample = JSON.parse(line)
        }
        onExited: {
            service.useNative = false;
            service.sample = null;
            retry.restart();
        }
    }

    Timer {
        id: retry
        interval: 5000
        onTriggered: sampler.running = true
    }

    Component.onCompleted: sampler.running = true
}
