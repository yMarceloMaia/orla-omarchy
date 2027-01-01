import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import "../../components"

// The dock tile and the panel. The panel's content only exists while it is open.
ToolButton {
    id: tile
    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
    required property var host
    readonly property var service: host.service
    readonly property bool manualIconOnly: host.preference("iconOnly", false)
    readonly property int dockExtraWidth: manualIconOnly || host.screenWidth < 1000 ? 0 : 58
    readonly property bool compact: host.vertical || host.compact === true || !dockExtraWidth
    readonly property bool keepOpen: panel.visible || parked
    // Read by the Slim layout.
    readonly property bool running: (service?.activeRuns ?? 0) > 0
    readonly property bool failed: !!service?.lastFailed
    readonly property string screenName: panel.dock?.screen?.name ?? ""
    // Hidden behind a file dialog, and coming back after it.
    property bool parked: false
    readonly property string status: running ? "Sending…" : !service?.lastStatus ? (failed ? "Failed" : "Ready") : String(service.lastStatus)
    Accessible.name: "HTTP client, " + status
    implicitWidth: compact ? host.edge : host.edge + dockExtraWidth
    implicitHeight: host.edge
    padding: Math.min(5, Math.max(0, (host.edge - 18) / 2))
    onClicked: panel.visible = !panel.visible
    // Right-click switches between the icon alone and the icon with the last status.
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: tile.host.savePreference("iconOnly", !tile.manualIconOnly)
    }
    Ui {
        id: theme
        host: tile.host
    }
    Connections {
        target: tile.service
        function onOpenOnChanged() {
            const mine = tile.service.openOn !== "" && tile.service.openOn === tile.screenName;
            if (mine !== panel.visible && !tile.parked)
                panel.visible = mine;
        }
        function onFileDialogsChanged() {
            if (tile.service.fileDialogs > 0 && panel.visible) {
                tile.parked = true;
                panel.visible = false;
            } else if (!tile.service.fileDialogs && tile.parked) {
                panel.visible = true;
                tile.parked = false;
            }
        }
    }

    // Two arrows passing: a request going out, a response coming back.
    component Mark: Item {
        id: mark
        Canvas {
            anchors.fill: parent
            antialiasing: true
            property color tone: theme.tone
            property color ink: Qt.alpha(tile.host.ink, 0.75)
            onToneChanged: requestPaint()
            onInkChanged: requestPaint()
            onWidthChanged: requestPaint()
            onPaint: {
                const c = getContext("2d"), s = width;
                c.reset();
                c.lineCap = c.lineJoin = "round";
                c.lineWidth = Math.max(1.8, s * 0.095);
                const arrow = (y, from, to, color) => {
                    const back = to > from ? -1 : 1;
                    c.strokeStyle = color;
                    c.beginPath();
                    c.moveTo(s * from, s * y);
                    c.lineTo(s * to, s * y);
                    c.moveTo(s * (to + back * 0.2), s * (y - 0.17));
                    c.lineTo(s * to, s * y);
                    c.lineTo(s * (to + back * 0.2), s * (y + 0.17));
                    c.stroke();
                };
                arrow(0.32, 0.1, 0.9, tone);
                arrow(0.7, 0.9, 0.1, ink);
            }
        }
    }
    contentItem: RowLayout {
        spacing: 6
        Mark {
            Layout.alignment: Qt.AlignCenter
            Layout.preferredWidth: Math.min(27, Math.max(18, tile.host.edge - 12))
            Layout.preferredHeight: Layout.preferredWidth
            Rectangle {
                visible: tile.compact && (tile.running || !!tile.service?.lastStatus || tile.failed)
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: -2
                width: 8
                height: 8
                radius: 4
                color: tile.running ? theme.tone : theme.status(tile.service?.lastStatus ?? 0)
                border.width: 1.5
                border.color: tile.host.background
            }
        }
        ColumnLayout {
            visible: !tile.compact
            Layout.fillWidth: true
            spacing: 0
            Text { text: "HTTP"; font.pixelSize: 10; color: Qt.alpha(tile.host.ink, 0.55) }
            Text {
                Layout.fillWidth: true
                text: tile.status
                elide: Text.ElideRight
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: tile.running || !tile.service?.lastStatus && !tile.failed ? tile.host.ink : theme.status(tile.service.lastStatus)
            }
        }
    }
    background: TileFace {
        ink: tile.host.ink
        surface: tile.host.background
        tone: theme.tone
        hovered: tile.hovered
        active: tile.keepOpen
        focused: tile.visualFocus
        raised: tile.host.cfg.tileFill === "raised"
        vertical: tile.host.vertical
        leftEdge: tile.host.leftEdge
        topEdge: tile.host.topEdge === true
    }

    DockPanel {
        id: panel
        tile: tile
        host: tile.host
        readonly property bool expanded: !!tile.service?.prefs.expanded
        readonly property bool answered: { tile.service?.runRev; return Object.keys(tile.service?.runs ?? {}).length > 0; }
        preferredWidth: expanded ? 1240 : 620
        maxHeight: expanded ? 900 : 560
        fixedHeight: expanded ? 900 : answered ? 520 : 212
        title: "HTTP Client"
        subtitle: { tile.service?.rev; return [tile.service?.doc?.name, tile.service?.environment?.name].filter(Boolean).join(" · "); }
        leading: Mark {
            width: 30
            height: 30
        }
        trailing: [
            Loader {
                active: panel.expanded && !!tile.service?.doc && panel.visible
                sourceComponent: SpacePickers {
                    ui: theme
                    service: tile.service
                    onPrompt: question => content.item?.handle(question)
                }
            },
            IconButton { visible: panel.expanded; ink: tile.host.ink; glyph: "download"; tip: "Import (Ctrl+I)"; onClicked: content.item?.handle({kind: "import"}) },
            IconButton { visible: panel.expanded; enabled: !!tile.service?.current; ink: tile.host.ink; glyph: "save"; tip: "Save request (Ctrl+S)"; onClicked: content.item?.save() },
            IconButton { ink: tile.host.ink; glyph: panel.expanded ? "chevron-down" : "sliders"; tip: (panel.expanded ? "Compact" : "Expanded") + " mode (Ctrl+Shift+E)"; onClicked: tile.service.setPref("expanded", !panel.expanded) }
        ]
        onVisibleChanged: if (visible) Qt.callLater(() => content.item?.focusUrl())
        onAcceptsKeyboardChanged: if (acceptsKeyboard) content.item?.focusUrl()
        onDismissed: {
            if (tile.parked || tile.service?.fileDialogs)
                return;
            if (tile.service?.openOn === tile.screenName)
                tile.service.openOn = "";
            tile.service?.rest();
        }
        Loader {
            id: content
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: !!tile.service && (panel.visible || tile.parked)
            sourceComponent: View {
                ui: theme
                service: tile.service
            }
        }
    }
}
