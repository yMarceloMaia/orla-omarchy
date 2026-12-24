import QtQuick
import QtQuick.Layouts
import "Model.js" as Model

// Status, time and size of the last exchange.
RowLayout {
    id: line
    required property var ui
    property var run: null
    readonly property var response: run?.running ? null : run?.response ?? null
    readonly property bool failed: !!response?.error
    property real elapsed: 0
    spacing: 10
    Timer {
        running: !!line.run?.running && line.visible
        interval: 100
        repeat: true
        triggeredOnStart: true
        onTriggered: line.elapsed = Date.now() - line.run.started
    }
    Rectangle {
        visible: !!line.response || !!line.run?.open
        readonly property color shade: line.run?.open ? line.ui.good : line.ui.status(line.failed ? 0 : line.response?.status ?? 0)
        implicitWidth: code.implicitWidth + 16
        implicitHeight: 24
        radius: 7
        color: Qt.alpha(shade, 0.17)
        Text {
            id: code
            anchors.centerIn: parent
            text: line.run?.open ? "Connected" : line.failed && !line.response.status ? "Failed" : line.response ? line.response.status + (line.response.reason ? " " + line.response.reason : "") : ""
            textFormat: Text.PlainText
            color: parent.shade
            font.pixelSize: 12
            font.weight: Font.Bold
        }
    }
    Text {
        visible: !!line.run?.running && !line.run.open
        text: (line.run?.progress || "Sending…") + " " + Model.duration(line.elapsed)
        textFormat: Text.PlainText
        color: line.ui.muted
        font.pixelSize: 12
        font.features: { "tnum": 1 }
    }
    Text {
        visible: !!line.response?.time
        text: Model.duration(line.response?.time ?? 0)
        color: line.ui.ink
        font.pixelSize: 12
        font.features: { "tnum": 1 }
    }
    Text {
        visible: line.response?.size !== undefined && !!line.response?.status
        text: Model.size(line.response?.size ?? 0) + (line.response?.capped ? " (stopped at the limit)" : "")
        color: line.ui.muted
        font.pixelSize: 12
        font.features: { "tnum": 1 }
    }
}
