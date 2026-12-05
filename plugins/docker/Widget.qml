import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../../components"

ToolButton {
    id: tile
    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
    required property var host
    readonly property var svc: host.service
    readonly property var rows: svc?.rows || []
    readonly property int activeCount: rows.filter(r => r.state === "running").length
    readonly property bool keepOpen: panel.visible
    readonly property color muted: Qt.alpha(host.ink, 0.68)
    readonly property bool light: host.background.hslLightness > 0.5
    readonly property color green: light ? "#17663e" : "#86dbaa"
    readonly property color blue: light ? "#12669a" : "#85cefa"
    readonly property color danger: light ? "#a43d32" : "#f2a196"
    function stateName(value) {
        const names = {running: "Running", exited: "Stopped", created: "Created", paused: "Paused", restarting: "Restarting", dead: "Inactive", removing: "Removing"}
        return names[value] || value || ""
    }
    readonly property int dockExtraWidth: 40
    readonly property bool compact: host.vertical || host.compact === true
    implicitWidth: compact ? host.edge : host.edge + dockExtraWidth
    padding: compact ? 3 : 6
    implicitHeight: host.edge
    Accessible.name: "Docker Manager"
    onClicked: panel.visible = !panel.visible
    background: TileFace {
        ink: tile.host.ink
        surface: tile.host.background
        tone: tile.blue
        hovered: tile.hovered
        active: tile.keepOpen
        focused: tile.visualFocus
        raised: tile.host.cfg.tileFill === "raised"
        vertical: tile.host.vertical
        leftEdge: tile.host.leftEdge
    }
    contentItem: RowLayout {
        spacing: 4
        Image {
            source: "docker.svg"
            fillMode: Image.PreserveAspectFit
            Layout.alignment: Qt.AlignCenter
            Layout.preferredWidth: 24
            Layout.preferredHeight: 24
        }
        Text {
            visible: !tile.compact
            color: tile.host.ink
            text: tile.svc?.online ? tile.activeCount : "–"
            font.pixelSize: 13
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
    }
    component Caption: Label {
        textFormat: Text.PlainText
        color: tile.host.ink
    }
    function ram(bytes) {
        return bytes >= 1073741824 ? (bytes / 1073741824).toFixed(1) + " GiB" : Math.round(bytes / 1048576) + " MiB"
    }
    readonly property int stoppedCount: rows.length - activeCount
    readonly property bool hasRam: rows.some(r => r.ram !== null)
    readonly property string summary: !svc?.online ? (svc?.locked ? "Locked" : "Unavailable")
        : !rows.length ? "No containers" : [activeCount + " running", stoppedCount ? stoppedCount + " stopped" : "",
           hasRam ? ram(rows.reduce((sum, r) => sum + (r.ram || 0), 0)) + " RAM" : ""].filter(Boolean).join(", ")
    function stateColor(state) {
        return state === "running" ? green : state === "restarting" || state === "paused" ? (light ? "#865208" : "#f2c379") : Qt.alpha(host.ink, 0.34);
    }
    component DockerMark: Rectangle {
        implicitWidth: 38
        implicitHeight: 38
        radius: 10
        color: Qt.alpha(tile.blue, 0.13)
        Image {
            anchors.centerIn: parent
            width: 24
            height: 24
            source: "docker.svg"
            fillMode: Image.PreserveAspectFit
        }
    }
    component StateDot: Rectangle {
        property string state
        implicitWidth: 8
        implicitHeight: 8
        radius: 4
        color: state === "running" || state === "restarting" || state === "paused" ? tile.stateColor(state) : "transparent"
        border.width: color.a === 0 ? 1.3 : 0
        border.color: Qt.alpha(tile.host.ink, 0.34)
    }
    PopupWindow {
        id: panel
        visible: false
        color: "transparent"
        anchor.item: tile
        anchor.edges: tile.host.vertical ? (tile.host.leftEdge ? Edges.Right : Edges.Left) : Edges.Top
        anchor.gravity: anchor.edges
        readonly property bool needsUnlock: !!tile.svc?.locked && !tile.svc?.online
        implicitWidth: Math.min(needsUnlock ? 408 : 520, tile.host.screenWidth - 16)
        implicitHeight: Math.min(needsUnlock ? unlockView.implicitHeight + 40 : tile.svc?.online ? 500 : 200, tile.host.screenHeight - tile.host.extent - 16)
        property string selected: ""
        property bool watching: false
        function watch(value) {
            if (watching === value) return
            watching = value
            if (tile.svc) tile.svc.panels += value ? 1 : -1
        }
        onVisibleChanged: {
            if (visible) selected = ""
            watch(visible)
        }
        Component.onDestruction: watch(false)
        readonly property var container: tile.rows.find(r => r.id === selected)
        function select(row) {
            selected = row.id
            tile.svc.message = ""
        }
        function openTerminal(op) {
            const args = op === "shell" ? ["exec", "-it", selected, "sh"] : ["logs", "--tail", "200", "--follow", selected]
            Quickshell.execDetached(["xdg-terminal-exec", "--"].concat(tile.svc.unlocked ? ["/usr/bin/pkexec", "--disable-internal-agent", tile.svc.helper, op, selected] : ["docker"].concat(args)))
        }
        GlassSurface {
            id: glassFace
            anchors.fill: parent
            radius: tile.host.panelRadius ?? 14
            ink: tile.host.ink
            background: tile.host.background
            glass: !!tile.host.glass
            glassOpacity: tile.host.glassOpacity ?? 0.5
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            palette.buttonText: tile.host.ink
            palette.button: tile.host.surface
            focus: true
            Keys.onEscapePressed: {
                if (panel.container) panel.selected = ""
                else panel.visible = false
            }
            spacing: 12
            ColumnLayout {
                id: unlockView
                visible: panel.needsUnlock
                Layout.fillWidth: true
                spacing: 14
                PanelHeader {
                    ink: tile.host.ink
                    tone: tile.blue
                    title: tile.svc?.authorizing ? "Waiting for confirmation" : "Docker is locked"
                    subtitle: "Docker"
                    onCloseRequested: panel.visible = false
                    leading: DockerMark {
                        Rectangle {
                            anchors.right: parent.right; anchors.bottom: parent.bottom
                            anchors.rightMargin: -3; anchors.bottomMargin: -3
                            width: 18; height: 18; radius: 6; color: tile.blue
                            border.width: 2; border.color: tile.host.background
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter; y: 3
                                width: 7; height: 7; radius: 3.5; color: "transparent"
                                border.width: 1.5; border.color: tile.host.background
                            }
                            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 7.5; width: 9; height: 6; radius: 1.5; color: tile.host.background }
                        }
                    }
                }
                Caption {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    color: Qt.alpha(tile.host.ink, 0.82)
                    text: tile.svc?.authorizing ? "Confirm the request in the system dialog." : tile.svc?.installed ? "Unlock read access to local containers and their metrics for up to 10 minutes." : "Install the helper once to unlock Docker with your system password."
                }
                Caption {
                    Layout.fillWidth: true; visible: !!tile.svc?.message
                    color: tile.muted; text: tile.svc?.message || ""; wrapMode: Text.WordWrap
                }
                Button {
                    id: unlockButton
                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                    Layout.fillWidth: true; implicitHeight: 38
                    enabled: !tile.svc?.authorizing
                    text: tile.svc?.authorizing ? "Waiting for confirmation…" : tile.svc?.installed ? "Unlock Docker" : "Install authentication helper"
                    onClicked: tile.svc.unlock()
                    contentItem: Caption {
                        text: unlockButton.text; font.weight: Font.DemiBold
                        color: tile.light ? "white" : "#112431"
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        radius: 9; color: unlockButton.hovered ? Qt.tint(tile.blue, Qt.alpha(tile.host.ink, 0.09)) : tile.blue
                        opacity: unlockButton.enabled ? 1 : 0.6
                        border.width: unlockButton.visualFocus ? 2 : 0
                        border.color: tile.host.ink
                    }
                }
            }
            PanelHeader {
                visible: !panel.needsUnlock
                ink: tile.host.ink
                tone: tile.blue
                title: panel.container ? panel.container.name : "Docker"
                subtitle: panel.container ? [panel.container.project, tile.stateName(panel.container.state)].filter(Boolean).join(", ") : tile.summary
                subtitleColor: !panel.container && tile.svc?.online && tile.activeCount ? tile.green : Qt.alpha(tile.host.ink, 0.66)
                onCloseRequested: panel.visible = false
                leading: [
                    IconButton {
                        visible: !!panel.container
                        ink: tile.host.ink
                        tone: tile.blue
                        glyph: "back"
                        tip: "All containers"
                        onClicked: panel.selected = ""
                    },
                    DockerMark { visible: !panel.container; x: 0 }
                ]
                actions: IconButton {
                    ink: tile.host.ink
                    tone: tile.blue
                    glyph: "restart"
                    tip: tile.svc?.busy ? "Refreshing…" : "Refresh"
                    enabled: !tile.svc?.busy
                    onClicked: tile.svc.refresh()
                }
            }
            Caption { visible: !panel.needsUnlock && !!tile.svc?.error; text: tile.svc?.error || ""; Layout.fillWidth: true; wrapMode: Text.WordWrap; color: tile.danger }
            Caption { visible: !panel.needsUnlock && !panel.container && !!tile.svc?.message; text: tile.svc?.message || ""; Layout.fillWidth: true; wrapMode: Text.Wrap; color: tile.muted }
            ColumnLayout {
                visible: !panel.needsUnlock && !tile.svc?.online
                Layout.fillWidth: true
                spacing: 4
                Caption { text: "Docker is not responding"; font.weight: Font.DemiBold }
                Caption { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: tile.muted; text: "Start the Docker service, then refresh." }
            }
            ColumnLayout {
                visible: !!tile.svc?.online && !tile.rows.length && !panel.container
                Layout.fillWidth: true
                spacing: 4
                Caption { text: "No containers"; font.weight: Font.DemiBold }
                Caption { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: tile.muted; text: "Containers in the current Docker context appear here, grouped by Compose project." }
            }
            ListView {
                id: list
                visible: !panel.needsUnlock && !panel.container && tile.rows.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 1
                model: tile.rows
                delegate: Column {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool firstOfGroup: index === 0 || tile.rows[index - 1]?.project !== modelData.project
                    width: list.width
                    topPadding: firstOfGroup && index > 0 ? 12 : 0
                    SectionLabel {
                        visible: row.firstOfGroup
                        width: parent.width
                        height: visible ? 24 : 0
                        ink: tile.host.ink
                        title: row.modelData.project || "Standalone"
                        count: tile.rows.filter(r => r.project === row.modelData.project && r.state === "running").length
                        countColor: tile.green
                    }
                    ToolButton {
                        id: entry
                        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                        width: parent.width
                        height: 40
                        leftPadding: 10
                        rightPadding: 6
                        hoverEnabled: true
                        onClicked: panel.select(row.modelData)
                        Accessible.name: row.modelData.name + ", " + tile.stateName(row.modelData.state)
                        background: Rectangle {
                            radius: 8
                            color: entry.hovered ? Qt.alpha(tile.host.ink, 0.045) : "transparent"
                            border.width: entry.visualFocus ? 1.5 : 0
                            border.color: tile.blue
                        }
                        contentItem: RowLayout {
                            spacing: 10
                            StateDot { state: row.modelData.state }
                            Caption {
                                Layout.fillWidth: true
                                text: row.modelData.name
                                elide: Text.ElideRight
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                color: row.modelData.state === "running" ? tile.host.ink : Qt.alpha(tile.host.ink, 0.62)
                            }
                            Caption {
                                text: row.modelData.state !== "running" ? tile.stateName(row.modelData.state)
                                    : row.modelData.cpu === null ? "" : row.modelData.cpu.toFixed(1) + "%   " + tile.ram(row.modelData.ram)
                                color: tile.muted
                                font.pixelSize: 12
                                font.features: { "tnum": 1 }
                            }
                            LineIcon {
                                Layout.preferredWidth: 14
                                Layout.preferredHeight: 14
                                name: "chevron"
                                color: Qt.alpha(tile.host.ink, entry.hovered ? 0.7 : 0.35)
                            }
                        }
                    }
                }
                ScrollBar.vertical: ScrollBar {}
            }
            ScrollView {
                id: actions
                visible: !!panel.container
                Layout.fillHeight: true
                Layout.fillWidth: true
                contentWidth: availableWidth
                ColumnLayout {
                    width: actions.availableWidth
                    spacing: 14
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Repeater {
                            model: [["CPU", panel.container?.cpu == null ? "—" : panel.container.cpu.toFixed(1) + "%"],
                                    ["Memory", panel.container?.ram == null ? "—" : tile.ram(panel.container.ram)],
                                    ["ID", (panel.container?.id || "").slice(0, 12)]]
                            delegate: ColumnLayout {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: 2
                                Caption { Layout.fillWidth: true; text: modelData[0]; color: tile.muted; font.pixelSize: 12 }
                                RowLayout {
                                    spacing: 4
                                    Caption {
                                        text: modelData[1]
                                        font.pixelSize: index === 2 ? 13 : 17
                                        font.family: index === 2 ? "monospace" : Qt.application.font.family
                                        font.weight: Font.DemiBold
                                        font.features: { "tnum": 1 }
                                    }
                                    IconButton {
                                        visible: index === 2
                                        implicitHeight: 24
                                        implicitWidth: 24
                                        ink: tile.host.ink
                                        tone: tile.blue
                                        glyph: "copy"
                                        tip: "Copy container ID"
                                        onClicked: {
                                            clipboard.text = panel.selected
                                            clipboard.selectAll()
                                            clipboard.copy()
                                            tile.svc.message = "Container ID copied."
                                        }
                                    }
                                }
                            }
                        }
                    }
                    SectionLabel { ink: tile.host.ink; title: "Inspect" }
                    Flow {
                        Layout.fillWidth: true
                        Layout.preferredHeight: childrenRect.height
                        spacing: 4
                        IconButton {
                            ink: tile.host.ink; tone: tile.blue
                            glyph: "logs"; label: "Live logs"
                            enabled: !tile.svc?.busyAction
                            onClicked: panel.openTerminal("logs")
                        }
                        IconButton {
                            ink: tile.host.ink; tone: tile.blue
                            glyph: "terminal"; label: "Open shell"
                            enabled: !tile.svc?.busyAction && panel.container?.state === "running"
                            onClicked: panel.openTerminal("shell")
                        }
                        IconButton {
                            ink: tile.host.ink; tone: tile.blue
                            glyph: "health"; label: "Health checks"
                            enabled: !tile.svc?.busyAction
                            onClicked: tile.svc.run("health", panel.selected)
                        }
                    }
                    SectionLabel { ink: tile.host.ink; title: "Container" }
                    Flow {
                        Layout.fillWidth: true
                        Layout.preferredHeight: childrenRect.height
                        spacing: 4
                        IconButton {
                            visible: ["exited", "created"].includes(panel.container?.state)
                            ink: tile.host.ink; tone: tile.green; primary: true
                            glyph: "play"; label: "Start"
                            enabled: !tile.svc?.busyAction
                            onClicked: tile.svc.run("start", panel.selected)
                        }
                        IconButton {
                            visible: panel.container?.state === "running"
                            ink: tile.host.ink; tone: tile.blue
                            glyph: "restart"; label: "Restart"
                            enabled: !tile.svc?.busyAction
                            onClicked: tile.svc.run("restart", panel.selected)
                        }
                        IconButton {
                            visible: panel.container?.state === "running"
                            ink: tile.host.ink; tone: tile.blue; danger: true
                            glyph: "stop"; label: "Stop"
                            enabled: !tile.svc?.busyAction
                            onClicked: tile.svc.run("stop", panel.selected)
                        }
                    }
                    TextEdit { id: clipboard; visible: false }
                    SectionLabel { visible: !!panel.container?.urls?.length; ink: tile.host.ink; title: "Published ports"; count: panel.container?.urls?.length || 0 }
                    Repeater {
                        model: panel.container?.urls || []
                        delegate: IconButton {
                            required property string modelData
                            Layout.maximumWidth: actions.availableWidth
                            ink: tile.host.ink; tone: tile.blue
                            glyph: "external"
                            label: modelData
                            onClicked: Qt.openUrlExternally(modelData)
                        }
                    }
                    Caption { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: tile.svc?.message || ""; visible: !!text; color: tile.muted }
                }
            }
        }
    }
}
