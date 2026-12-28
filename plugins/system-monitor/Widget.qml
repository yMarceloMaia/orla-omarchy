import "../../components"
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

ToolButton {
    id: widget
    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
    required property var host

    readonly property var sample: host.service?.sample ?? null
    readonly property bool manualIconOnly: host.preference("iconOnly", false)
    readonly property int dockExtraWidth: !manualIconOnly && !host.vertical ? 136 : 0
    readonly property bool compact: manualIconOnly || host.compact || host.vertical
    readonly property bool small: host.edge < 36
    readonly property bool keepOpen: details.visible
    readonly property color surface: host.background
    readonly property color muted: Qt.alpha(host.ink, 0.7)
    readonly property color temperatureInk: surface.hslLightness > 0.5 ? "#875118" : "#f1c082"
    readonly property var metrics: [
        {name: "CPU", value: percent(sample?.cpu), detail: Tr.t("Total system load"),
            fraction: Number.isFinite(sample?.cpu) ? sample.cpu / 100 : NaN},
        {name: "RAM", value: memoryPercent(sample?.ram), detail: memoryDetail(sample?.ram), fraction: memoryRatio(sample?.ram)},
        {name: Tr.t("Swap"), value: memoryPercent(sample?.swap), detail: memoryDetail(sample?.swap), fraction: memoryRatio(sample?.swap)},
        {name: Tr.t("Temp"), value: sample?.temperature ? Math.round(sample.temperature.celsius) + "°C" : "—",
            detail: sample?.temperature?.source ?? Tr.t("CPU temperature sensor unavailable"), fraction: NaN}
    ]
    Accessible.name: Tr.t("System Monitor")
    implicitWidth: compact ? host.edge : host.edge + dockExtraWidth
    implicitHeight: host.edge
    horizontalPadding: compact ? 3 : 8
    verticalPadding: compact ? 3 : Math.min(4, Math.max(1, (host.edge - 32) / 2))
    onClicked: details.visible = !details.visible

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: widget.host.savePreference("iconOnly", !widget.manualIconOnly)
    }

    function percent(value) {
        return Number.isFinite(value) ? Math.round(value) + "%" : "—";
    }
    function memoryRatio(memory) {
        return memory?.total > 0 ? memory.used / memory.total : NaN;
    }
    function memoryPercent(memory) {
        return percent(memoryRatio(memory) * 100);
    }
    function bytes(value) {
        return value >= 1073741824 ? (value / 1073741824).toFixed(1) + " GiB" : Math.round(value / 1048576) + " MiB";
    }
    function memoryDetail(memory) {
        if (!memory)
            return Tr.t("Reading unavailable");
        if (!memory.total)
            return Tr.t("No swap configured");
        return Tr.t("%1 of %2").arg(bytes(memory.used)).arg(bytes(memory.total));
    }

    component MeterGlyph: Rectangle {
        radius: 8
        color: Qt.alpha(widget.host.accent, 0.12)
        Row {
            anchors.centerIn: parent
            spacing: 3
            Repeater {
                model: 3
                delegate: Rectangle {
                    required property int index
                    readonly property real fraction: widget.metrics[index].fraction
                    width: 4
                    height: 14
                    radius: 2
                    color: Qt.alpha(widget.host.accent, 0.25)
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: Number.isFinite(parent.fraction) ? parent.height * Math.max(0, Math.min(1, parent.fraction)) : 0
                        radius: 2
                        color: widget.host.accent
                    }
                }
            }
        }
    }

    component MeterTrack: Rectangle {
        id: track
        required property real fraction
        radius: height / 2
        color: Qt.alpha(widget.host.ink, 0.12)
        Rectangle {
            width: Number.isFinite(track.fraction) ? track.width * Math.max(0, Math.min(1, track.fraction)) : 0
            height: track.height
            radius: track.radius
            color: widget.host.accent
        }
    }

    contentItem: Item {
        MeterGlyph {
            visible: widget.compact
            anchors.centerIn: parent
            width: Math.min(29, parent.width)
            height: width
        }
        RowLayout {
            visible: !widget.compact
            anchors.fill: parent
            uniformCellSizes: true
            spacing: 6
            Repeater {
                model: 4
                delegate: ColumnLayout {
                    id: summary
                    required property int index
                    readonly property var reading: widget.metrics[index]
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: summary.reading.name
                        font.pixelSize: 10
                        color: widget.muted
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: summary.index === 3 ? summary.reading.value.replace("°C", "°") : summary.reading.value
                        font.pixelSize: widget.small ? 11 : 13
                        font.weight: Font.DemiBold
                        color: summary.index === 3 && widget.sample?.temperature ? widget.temperatureInk : widget.host.ink
                    }
                    Item {
                        visible: !widget.small
                        Layout.fillWidth: true
                        Layout.preferredHeight: 3
                        MeterTrack {
                            visible: summary.index < 3
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: 2
                            fraction: summary.reading.fraction
                        }
                    }
                }
            }
        }
    }
    background: TileFace {
        ink: widget.host.ink
        surface: widget.surface
        tone: widget.host.accent
        hovered: widget.hovered
        active: widget.keepOpen
        focused: widget.visualFocus
        raised: widget.host.cfg.tileFill === "raised"
        vertical: widget.host.vertical
        leftEdge: widget.host.leftEdge
        topEdge: widget.host.topEdge === true
    }

    PopupWindow {
        id: details
        visible: false
        color: "transparent"
        anchor.item: widget
        anchor.edges: widget.host.vertical ? (widget.host.leftEdge ? Edges.Right : Edges.Left) : widget.host.topEdge ? Edges.Bottom : Edges.Top
        anchor.gravity: anchor.edges
        implicitWidth: Math.min(330, widget.host.screenWidth - 16)
        implicitHeight: readings.implicitHeight + 36
        GlassSurface {
            id: glassFace
            anchors.fill: parent
            radius: widget.host.panelRadius ?? 14
            ink: widget.host.ink
            background: widget.host.background
            glass: !!widget.host.glass
            glassOpacity: widget.host.glassOpacity ?? 0.72
        }
        ColumnLayout {
            id: readings
            anchors.fill: parent
            anchors.margins: 18
            spacing: 14
            PanelHeader {
                ink: widget.host.ink
                tone: widget.host.accent
                title: Tr.t("System Monitor")
                subtitle: widget.sample ? Tr.t("Updates every 2 seconds") : Tr.t("Waiting for the first reading")
                onCloseRequested: details.visible = false
                leading: MeterGlyph {
                    width: 36
                    height: 36
                }
            }
            Repeater {
                model: 4
                delegate: ColumnLayout {
                    id: metric
                    required property int index
                    readonly property var reading: widget.metrics[index]
                    Layout.fillWidth: true
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: metric.index === 3 ? Tr.t("CPU temperature") : metric.reading.name
                            font.weight: Font.Medium
                            color: widget.host.ink
                        }
                        Text {
                            textFormat: Text.PlainText
                            text: metric.reading.value
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            color: metric.index === 3 && widget.sample?.temperature ? widget.temperatureInk : widget.host.ink
                        }
                    }
                    MeterTrack {
                        visible: Number.isFinite(metric.reading.fraction)
                        Layout.fillWidth: true
                        implicitHeight: 4
                        fraction: metric.reading.fraction
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: metric.reading.detail
                        font.pixelSize: 11
                        color: widget.muted
                        elide: Text.ElideRight
                    }
                }
            }
            IconButton {
                Layout.alignment: Qt.AlignRight
                Layout.topMargin: 2
                ink: widget.host.ink
                tone: widget.host.accent
                glyph: "terminal"
                label: Tr.t("Open btop")
                onClicked: {
                    details.visible = false;
                    Quickshell.execDetached(["systemd-run", "--user", "--scope", "--quiet", "--collect",
                        "--", "xdg-terminal-exec", "--", "btop"]);
                }
            }
        }
    }
}
