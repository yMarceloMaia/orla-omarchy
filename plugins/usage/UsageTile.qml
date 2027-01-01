import QtQuick
import "../../components"
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

ToolButton {
    id: tile
    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
    property bool raisedFill: false
    required property string profile
    required property string summaryPeriod
    signal selectSummaryPeriod(string period)
    readonly property string displayedPeriod: (summaryPeriod === "5 hours" || summaryPeriod === "5 horas") ? "5 hours" : "Weekly"
    readonly property int accountIndex: names.indexOf(profile)
    readonly property bool compact: accountIndex >= 0
    property bool condensed: false
    property int preferredEdge: edge
    readonly property int dockExtraWidth: compact ? 0 : Math.max(0, preferredSummaryWidth - preferredEdge)
    readonly property int preferredSummaryWidth: names.length * 62 + 10
    signal selectProfile(string name)
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: tile.selectProfile(tile.names[tile.accountIndex + 1] || "all")
    }
    required property int edge
    required property bool vertical
    required property bool leftEdge
    property bool topEdge: false
    required property bool busy
    required property var accounts
    required property color ink
    required property color surface
    property bool glass: false
    property real glassOpacity: 0.72
    property real panelRadius: 14
    signal refresh()
    readonly property bool opened: details.visible
    readonly property var names: accounts.length ? accounts.map(a => a.name) : ["Claude", "Codex"]
    function paletteIndex(index) {
        return names[index] === "Codex" ? 2 : index > 0 ? 1 : 0;
    }
    function tint(index) {
        return ["#e49a76", "#deb66d", "#79aea7"][paletteIndex(index)];
    }
    function quotaFor(index, period) {
        return accounts[index]?.windows.find(w => w.label === period);
    }
    width: vertical || compact || condensed ? edge : preferredSummaryWidth
    height: edge
    padding: 5
    readonly property bool showAccountHint: visible && compact && hovered && !details.visible
    Accessible.name: compact ? names[accountIndex] + " · weekly usage" : "Plan usage · " + displayedPeriod + " · " + names.join(", ")
    onClicked: details.visible = !details.visible
    background: Rectangle {
        WidgetBevel { ink: tile.ink; visible: tile.raisedFill; matte: !tile.compact }
        radius: Math.min(10, Math.min(width, height) * 0.28)
        color: tile.opened ? Qt.tint(tile.surface, Qt.alpha(tile.tint(0), 0.17)) : Qt.tint(tile.surface, Qt.alpha(tile.ink, tile.hovered ? 0.10 : 0.04))
        gradient: tile.compact ? accountFill : null
        border.width: tile.opened || tile.visualFocus ? 1.5 : 1
        ActiveMark {
            active: tile.opened
            tone: tile.compact ? "#fff9f1" : tile.tint(0)
            vertical: tile.vertical
            leftEdge: tile.leftEdge
            topEdge: tile.topEdge
        }
        Gradient {
            id: accountFill
            GradientStop { position: 0; color: ["#875036", "#806027", "#386963"][tile.paletteIndex(tile.accountIndex)] }
            GradientStop { position: 1; color: ["#492b21", "#44351d", "#203e3c"][tile.paletteIndex(tile.accountIndex)] }
        }
        border.color: tile.compact ? Qt.alpha(tile.tint(tile.accountIndex), tile.hovered || tile.opened ? 0.95 : 0.55) : tile.opened ? Qt.alpha(tile.tint(0), 0.9) : Qt.alpha(tile.ink, 0.16)
    }
    contentItem: Item {
        Item {
            id: dial
            visible: tile.compact
            anchors.fill: parent
            readonly property var quota: tile.quotaFor(tile.accountIndex, "Weekly")
            property double now: Date.now()
            readonly property int hours: quota?.reset ? Math.max(0, Math.ceil((quota.reset * 1000 - now) / 3600000)) : 0
            Timer { running: dial.visible; repeat: true; triggeredOnStart: true; interval: 60000; onTriggered: dial.now = Date.now() }
            Canvas {
                id: ring
                anchors.fill: parent
                readonly property real used: dial.quota?.used || 0
                readonly property color tint: tile.tint(Math.max(0, tile.accountIndex))
                readonly property color track: Qt.alpha(tint, 0.23)
                onUsedChanged: requestPaint()
                onTintChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const radius = Math.min(width, height) * 0.44;
                    ctx.lineWidth = Math.max(2, radius * 0.22);
                    ctx.lineCap = "round";
                    for (const [fraction, color] of [[1, track], [used / 100, tint]]) {
                        if (fraction <= 0) continue;
                        ctx.beginPath();
                        ctx.strokeStyle = color;
                        ctx.arc(width / 2, height / 2, radius, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * fraction);
                        ctx.stroke();
                    }
                }
            }
            Column {
                anchors.centerIn: parent
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: dial.quota ? Math.round(dial.quota.used) + "%" : "—"
                    font.bold: true; font.pixelSize: Math.max(8, Math.round(dial.width * 0.24)); color: "#fff9f1"
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: dial.width >= 32 && !!dial.quota?.reset
                    text: (dial.hours >= 24 ? Math.floor(dial.hours / 24) + "d " : "") + dial.hours % 24 + "h"
                    font.pixelSize: Math.max(7, Math.round(dial.width * 0.16)); color: "#fff0da"
                }
            }
        }
        Row {
            visible: !tile.vertical && !tile.compact && !tile.condensed
            anchors.centerIn: parent
            spacing: 6
            Repeater {
                model: tile.names
                Column {
                    id: summary
                    required property int index
                    required property string modelData
                    readonly property var quota: tile.quotaFor(index, tile.displayedPeriod)
                    width: 56
                    spacing: 1
                    Text { text: parent.modelData; textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; color: tile.ink; font.pixelSize: 10 }
                    Text { text: summary.quota ? Math.round(summary.quota.used) + "%" : "—"; color: tile.ink; font.pixelSize: tile.edge < 40 ? 11 : 14; font.bold: true }
                    Rectangle {
                        width: parent.width; height: 3; radius: 1.5
                        color: Qt.alpha(tile.ink, 0.16)
                        Rectangle { width: parent.width * (summary.quota?.used || 0) / 100; height: parent.height; radius: parent.radius; color: tile.tint(summary.index) }
                    }
                }
            }
        }
        Column {
            visible: (tile.vertical || tile.condensed) && !tile.compact
            anchors.centerIn: parent
            spacing: tile.edge < 30 ? 3 : 4
            Repeater {
                model: tile.names.length
                Rectangle {
                    required property int index
                    width: tile.edge * 0.64; height: tile.edge < 30 ? 3 : 4; radius: 2
                    color: Qt.alpha(tile.ink, 0.18)
                    Rectangle { width: parent.width * (tile.quotaFor(parent.index, tile.displayedPeriod)?.used || 0) / 100; height: parent.height; color: tile.tint(parent.index); radius: 2 }
                }
            }
        }
    }
    function resetText(reset, now) {
        if (!reset)
            return "";
        const minutes = Math.max(0, Math.round((reset * 1000 - now) / 60000));
        if (minutes < 60)
            return "resets in " + minutes + "m";
        const hours = Math.floor(minutes / 60);
        return "resets in " + (hours >= 24 ? Math.floor(hours / 24) + "d" + (hours % 24 ? " " + hours % 24 + "h" : "") : hours + "h" + (minutes % 60 ? " " + minutes % 60 + "m" : ""));
    }
    PopupWindow {
        id: details
        visible: false
        grabFocus: true
        color: "transparent"
        anchor.item: tile
        anchor.edges: tile.vertical ? (tile.leftEdge ? Edges.Right : Edges.Left) : tile.topEdge ? Edges.Bottom : Edges.Top
        anchor.gravity: anchor.edges
        implicitWidth: 372
        implicitHeight: body.implicitHeight + 36
        property double now: Date.now()
        Timer { running: details.visible; repeat: true; triggeredOnStart: true; interval: 30000; onTriggered: details.now = Date.now() }
        GlassSurface {
            id: glassFace
            anchors.fill: parent
            radius: tile.panelRadius
            ink: tile.ink
            background: tile.surface
            glass: tile.glass
            glassOpacity: tile.glassOpacity
        }
        ColumnLayout {
            id: body
            anchors.fill: parent
            anchors.margins: 18
            palette.buttonText: tile.ink
            focus: true
            Keys.onEscapePressed: details.visible = false
            spacing: 14
            PanelHeader {
                ink: tile.ink
                tone: tile.tint(0)
                title: "Plan usage"
                subtitle: tile.names.join(" and ")
                onCloseRequested: details.visible = false
                actions: IconButton {
                    ink: tile.ink
                    tone: tile.tint(0)
                    glyph: "restart"
                    tip: tile.busy ? "Refreshing…" : "Refresh"
                    enabled: !tile.busy
                    onClicked: tile.refresh()
                }
            }
            Repeater {
                model: tile.names
                ColumnLayout {
                    id: profile
                    required property int index
                    required property string modelData
                    Layout.fillWidth: true
                    spacing: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle { implicitWidth: 8; implicitHeight: 8; radius: 4; color: tile.tint(profile.index) }
                        SectionLabel { ink: tile.ink; title: profile.modelData }
                    }
                    Label {
                        visible: !!text
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: tile.accounts[profile.index]?.error || (!tile.accounts.length ? "Loading…" : "")
                        color: Qt.alpha(tile.ink, 0.66)
                        font.pixelSize: 12
                    }
                    Repeater {
                        model: tile.accounts[profile.index]?.windows || []
                        ColumnLayout {
                            id: period
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.leftMargin: 16
                            spacing: 4
                            RowLayout {
                                Layout.fillWidth: true
                                Label { text: period.modelData.label; font.pixelSize: 13; font.weight: Font.Medium; color: tile.ink }
                                Label {
                                    Layout.fillWidth: true
                                    text: tile.resetText(period.modelData.reset, details.now)
                                    font.pixelSize: 12
                                    color: Qt.alpha(tile.ink, 0.6)
                                    elide: Text.ElideRight
                                    Accessible.name: period.modelData.reset ? "Resets " + Qt.formatDateTime(new Date(period.modelData.reset * 1000), "dd/MM HH:mm") : ""
                                    ToolTip.visible: resetHover.hovered && !!period.modelData.reset
                                    ToolTip.text: period.modelData.reset ? Qt.formatDateTime(new Date(period.modelData.reset * 1000), "ddd d MMM, HH:mm") : ""
                                    HoverHandler { id: resetHover }
                                }
                                Label {
                                    text: Math.round(period.modelData.used) + "%"
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    font.features: { "tnum": 1 }
                                    color: period.modelData.used >= 90 ? (tile.surface.hslLightness > 0.5 ? "#b03a3a" : "#ff9e9e") : tile.ink
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 6; radius: 3
                                color: Qt.alpha(tile.ink, 0.12)
                                Rectangle { width: parent.width * Math.min(1, period.modelData.used / 100); height: parent.height; radius: 3; color: tile.tint(profile.index) }
                            }
                        }
                    }
                }
            }
            RowLayout {
                visible: !tile.compact
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 8
                Label {
                    Layout.fillWidth: true
                    text: "The dock shows"
                    color: Qt.alpha(tile.ink, 0.66)
                    font.pixelSize: 12
                }
                SegmentedTabs {
                    ink: tile.ink
                    tone: tile.tint(0)
                    current: tile.displayedPeriod
                    model: [{id: "Weekly", label: "Weekly"}, {id: "5 hours", label: "5 hours"}]
                    onPicked: id => tile.selectSummaryPeriod(id)
                }
            }
        }
    }
}
