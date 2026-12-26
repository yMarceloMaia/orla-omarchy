import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// Runs the requests of a folder in order, carrying saved values and cookies along.
ColumnLayout {
    id: pane
    required property var ui
    required property var service
    required property string folderId
    readonly property var run: service.run("run:" + folderId)
    readonly property var steps: { service.rev; return run?.items ?? Model.sequence(service.doc, folderId).filter(item => item.kind === "http" || item.kind === "graphql").map(item => ({id: item.id, name: Model.label(item), badge: Model.badge(item), method: item.method})); }
    spacing: 12
    RowLayout {
        Layout.fillWidth: true
        spacing: 10
        IconButton {
            ink: pane.ui.ink
            tone: pane.run?.running ? pane.ui.bad : pane.ui.tone
            primary: true
            glyph: pane.run?.running ? "stop" : "play"
            label: pane.run?.running ? "Stop" : "Run " + pane.steps.length + (pane.steps.length === 1 ? " request" : " requests")
            enabled: pane.steps.length > 0
            onClicked: pane.run?.running ? pane.service.stop("run:" + pane.folderId) : pane.service.runAll(pane.folderId, {stopOnFailure: stopper.checked, delay: Number(delay.text) || 0})
        }
        Toggle { id: stopper; ui: pane.ui; name: "Stop at the first failure" }
        Text { text: "Stop at the first failure"; color: pane.ui.muted; font.pixelSize: 12 }
        Field { id: delay; Layout.preferredWidth: 64; ui: pane.ui; name: "Pause between requests"; placeholderText: "0"; validator: IntValidator { bottom: 0; top: 60000 } }
        Text { text: "ms between requests"; color: pane.ui.muted; font.pixelSize: 12 }
        Item { Layout.fillWidth: true }
        Text {
            visible: !!pane.run?.summary
            text: (pane.run?.summary?.passed ?? 0) + " of " + (pane.run?.summary?.total ?? 0) + " passed"
            color: pane.run?.summary?.passed === pane.run?.summary?.total ? pane.ui.good : pane.ui.bad
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
    }
    ListView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 2
        model: pane.steps
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        delegate: Rectangle {
            id: step
            required property var modelData
            required property int index
            readonly property var result: pane.run?.results?.[index] ?? null
            readonly property var problems: result?.error ? [result.error] : (result?.tests ?? []).filter(test => !test.ok).map(test => test.name + (test.detail ? ": " + test.detail : ""))
            width: ListView.view.width - 10
            implicitHeight: column.implicitHeight + 14
            radius: 8
            color: over.hovered ? Qt.alpha(pane.ui.ink, 0.06) : Qt.alpha(pane.ui.ink, 0.03)
            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: pane.service.openTab(step.modelData.id) }
            ColumnLayout {
                id: column
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 10
                spacing: 3
                RowLayout {
                    spacing: 10
                    LineIcon {
                        width: 14
                        height: 14
                        name: ({passed: "check", failed: "close", running: "clock"})[step.result?.state] ?? "more"
                        color: ({passed: pane.ui.good, failed: pane.ui.bad})[step.result?.state] ?? pane.ui.faint
                    }
                    Text { Layout.preferredWidth: 38; text: step.modelData.badge; color: pane.ui.method(step.modelData.method); font.pixelSize: 11; font.weight: Font.Bold }
                    Text { Layout.fillWidth: true; text: step.modelData.name; textFormat: Text.PlainText; elide: Text.ElideRight; color: pane.ui.ink; font.pixelSize: 13 }
                    Text { visible: !!step.result?.tests?.length; text: (step.result?.tests ?? []).filter(test => test.ok).length + "/" + (step.result?.tests?.length ?? 0) + " tests"; color: pane.ui.muted; font.pixelSize: 12 }
                    Text { visible: !!step.result?.status; text: step.result?.status ?? ""; color: pane.ui.status(step.result?.status ?? 0); font.pixelSize: 12; font.weight: Font.Bold }
                    Text { visible: step.result?.ms !== undefined; text: Model.duration(step.result?.ms ?? 0); color: pane.ui.muted; font.pixelSize: 12 }
                }
                Repeater {
                    model: step.problems
                    Text { required property string modelData; Layout.fillWidth: true; Layout.leftMargin: 24; text: modelData; textFormat: Text.PlainText; wrapMode: Text.Wrap; color: pane.ui.bad; font.pixelSize: 12 }
                }
            }
        }
    }
}
