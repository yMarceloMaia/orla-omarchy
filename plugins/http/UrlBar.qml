import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// Method, URL and Send, shared by the compact and expanded modes. Pasting a cURL command imports it.
RowLayout {
    id: bar
    required property var ui
    required property var service
    property var item: null
    property var names: []
    readonly property var run: item ? service.run(item.id) : null
    readonly property bool running: !!run?.running
    signal urlChanged
    spacing: 6
    function focusUrl() {
        url.forceActiveFocus();
        url.selectAll();
    }
    function reload() {
        url.text = item?.url ?? "";
        url.held = url.text.length;
    }
    onItemChanged: reload()
    Component.onCompleted: reload()

    Picker {
        id: method
        visible: !["ws", "graphql"].includes(bar.item?.kind)
        ui: bar.ui
        name: "Method"
        bold: true
        menuWidth: 150
        implicitWidth: 104
        implicitHeight: 34
        current: { bar.service.rev; return bar.item?.method ?? "GET"; }
        placeholder: current
        textColor: bar.ui.method(current)
        options: Model.METHODS.map(name => ({id: name, label: name, color: String(bar.ui.method(name))}))
        onPicked: id => {
            bar.item.method = id;
            bar.service.changed();
        }
    }
    Field {
        id: url
        property int held: 0
        Layout.fillWidth: true
        implicitHeight: 34
        ui: bar.ui
        names: bar.names
        name: "URL"
        code: !!text
        placeholderText: { bar.service.rev; const base = bar.service.environment?.baseUrl || bar.service.doc?.baseUrl; return base ? "/path under " + base : "https://api.example.com/users, or paste a cURL command"; }
        onTextEdited: {
            // Several characters at once are a paste.
            const pasted = text.length - held > 5;
            held = text.length;
            if (pasted && /^\s*(\$\s+)?curl\s/.test(text)) {
                const command = text;
                bar.reload();
                bar.service.importFrom({text: command});
                return;
            }
            bar.item.url = text.trim();
            Model.syncPath(bar.item);
            bar.urlChanged();
            bar.service.touch();
            nameTimer.restart();
        }
        onAccepted: bar.service.send(bar.item.id)
    }
    // Tab titles and the sidebar follow the URL, without redrawing on every key.
    Timer {
        id: nameTimer
        interval: 400
        onTriggered: bar.service.rev++
    }
    ToolButton {
        id: button
        implicitHeight: 34
        implicitWidth: 92
        hoverEnabled: true
        Accessible.name: bar.running ? "Cancel request" : "Send request"
        ToolTip.visible: hovered
        ToolTip.delay: 600
        ToolTip.text: bar.running ? "Stop" : "Ctrl+Enter"
        onClicked: bar.running ? bar.service.stop(bar.item.id) : bar.service.send(bar.item.id)
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 8
            readonly property color fill: bar.running ? bar.ui.bad : bar.ui.tone
            color: Qt.alpha(fill, button.down ? 0.42 : button.hovered ? 0.34 : 0.24)
            border.width: button.visualFocus ? 1.5 : 1
            border.color: Qt.alpha(fill, button.visualFocus ? 1 : 0.55)
        }
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 7
                LineIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 12
                    height: 12
                    name: bar.running ? "stop" : "play"
                    color: bar.ui.ink
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: bar.running ? "Stop" : ["ws", "sse"].includes(bar.item?.kind) ? "Connect" : "Send"
                    color: bar.ui.ink
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
            }
        }
    }
}
