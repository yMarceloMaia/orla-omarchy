import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import "../../components"

ToolButton {
    id: tile
    required property var host
    readonly property var bin: host.service
    readonly property bool keepOpen: panel.visible || receiver.containsDrag
    readonly property string summary: bin.count < 0 ? Tr.t("Trash unavailable") : Tr.n(bin.count, "1 item", "%1 items")
    property bool confirming: false
    // The confirmation replaces the first button in place on a bottom dock.
    Timer {
        id: doubleClickGuard
        interval: Qt.styleHints.mouseDoubleClickInterval + 100
        running: tile.confirming
    }
    implicitWidth: host.edge
    implicitHeight: host.edge
    padding: Math.round(host.edge * 0.07)
    Accessible.name: Tr.t("Trash") + " · " + summary
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    onHoveredChanged: host.tip(tile, hovered && !keepOpen)
    onClicked: panel.visible = !panel.visible
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: {
            panel.visible = true;
            tile.confirming = tile.bin.count > 0;
        }
    }
    Connections {
        target: tile.bin
        function onFailed(owner) {
            if (owner === tile) panel.visible = true;
        }
        function onCountChanged() { tile.confirming = false; }
        function onBusyChanged() {
            if (tile.bin.busy) tile.confirming = false;
        }
    }
    background: TileFace {
        ink: tile.host.ink
        surface: tile.host.background
        tone: tile.host.accent
        active: tile.keepOpen
        hovered: tile.hovered
        focused: tile.visualFocus
        raised: tile.host.cfg.tileFill === "raised"
        vertical: tile.host.vertical
        leftEdge: tile.host.leftEdge
        topEdge: tile.host.topEdge
    }
    contentItem: Image {
        source: "bin.svg"
        sourceSize: Qt.size(96, 96)
        Image {
            anchors.fill: parent
            visible: tile.bin.count > 0
            source: "paper.svg"
            sourceSize: Qt.size(96, 96)
            fillMode: Image.PreserveAspectFit
        }
        fillMode: Image.PreserveAspectFit
        scale: receiver.containsDrag ? 1.12 : 1
        opacity: tile.bin.busy ? 0.55 : 1
    }
    DropArea {
        id: receiver
        anchors.fill: parent
        keys: ["text/uri-list"]
        function acceptFiles(event, dropping) {
            const urls = Array.from(event.urls || [], url => url.toString());
            if (tile.bin.busy || !urls.length || !urls.every(url => /^file:\/\/(localhost)?\/[^/]/i.test(url))) {
                event.accepted = false;
                return;
            }
            const action = event.supportedActions & Qt.MoveAction ? Qt.MoveAction : Qt.CopyAction;
            if (!(event.supportedActions & action)) {
                event.accepted = false;
                return;
            }
            event.accept(action);
            if (dropping) {
                tile.bin.run(["--", ...new Set(urls)], tile);
            }
        }
        onEntered: event => acceptFiles(event, false)
        onDropped: event => acceptFiles(event, true)
    }

    DockPanel {
        id: panel
        tile: tile
        host: tile.host
        title: Tr.t("Trash")
        subtitle: tile.bin.busy ? Tr.t("Working…") : tile.summary
        preferredWidth: 400
        fullSurface: true
        onVisibleChanged: {
            tile.bin.panels += visible ? 1 : -1;
            tile.host.tip(tile, false);
            if (!visible) tile.confirming = false;
        }
        Text {
            visible: !!tile.bin.error
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: tile.bin.error
            color: tile.host.background.hslLightness > 0.5 ? "#aa2733" : "#ff9494"
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }
        Text {
            visible: tile.confirming || !list.count
            Layout.fillWidth: true
            text: tile.confirming ? Tr.t("Permanently delete everything in the Trash? This cannot be undone.")
                : tile.bin.loading ? Tr.t("Loading…") : tile.bin.count < 0 ? Tr.t("Trash unavailable") : Tr.t("Drop files or folders on the Trash icon.")
            color: panel.ink
            wrapMode: Text.Wrap
            font.pixelSize: 13
        }
        ListView {
            id: list
            visible: count > 0 && !tile.confirming
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(320, count * 48)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            model: tile.bin.rows
            delegate: RowLayout {
                required property var modelData
                width: list.width - 10
                height: 48
                spacing: 10
                Image {
                    Layout.preferredWidth: 26
                    Layout.preferredHeight: 26
                    source: Quickshell.iconPath(modelData.folder ? "folder" : "text-x-generic", true)
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        text: modelData.name
                        textFormat: Text.PlainText
                        color: panel.ink
                        font.pixelSize: 13
                        maximumLineCount: 1
                        elide: Text.ElideMiddle
                    }
                    Text {
                        Layout.fillWidth: true
                        text: modelData.path
                        textFormat: Text.PlainText
                        color: panel.muted
                        font.pixelSize: 11
                        maximumLineCount: 1
                        elide: Text.ElideMiddle
                    }
                }
                IconButton {
                    ink: panel.ink
                    glyph: "restart"
                    tip: Tr.t("Restore")
                    enabled: !tile.bin.busy && !!modelData.path
                    onClicked: tile.bin.run(["--restore", "--", modelData.uri], tile)
                }
            }
        }
        RowLayout {
            visible: tile.bin.count > 0
            Layout.alignment: Qt.AlignRight
            IconButton {
                visible: tile.confirming
                ink: panel.ink
                glyph: "close"
                label: Tr.t("Cancel")
                onClicked: tile.confirming = false
            }
            IconButton {
                ink: panel.ink
                glyph: "trash"
                label: tile.confirming ? Tr.t("Delete permanently") : Tr.t("Empty Trash")
                enabled: !tile.bin.busy && !tile.bin.loading && !doubleClickGuard.running
                primary: tile.confirming
                tone: tile.host.background.hslLightness > 0.5 ? "#aa2733" : "#ff9494"
                onClicked: {
                    if (tile.confirming) tile.bin.run(["--empty"], tile);
                    else tile.confirming = true;
                }
            }
        }
    }
}
