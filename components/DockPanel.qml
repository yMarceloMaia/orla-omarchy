import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

// A panel that opens beside its dock tile: the shared chrome of Orla's widget panels.
// Content goes in the body, a ColumnLayout under the header. Children can use Layout.fillHeight.
PanelWindow {
    id: panel
    required property Item tile
    required property var host
    property string title
    property string subtitle
    property int preferredWidth: 460
    property int maxHeight: 620
    // 0 fits the content; otherwise the panel keeps this height and the body fills it.
    property int fixedHeight: 0
    property alias leading: header.leading
    property alias trailing: header.actions
    default property alias content: body.data
    readonly property color ink: host.ink
    readonly property color muted: Qt.alpha(host.ink, 0.66)
    readonly property var dock: tile.QsWindow.window
    signal dismissed
    visible: false
    screen: dock?.screen ?? null
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "orla-widget-panel"
    // Mapping a keyboard-interactive layer can pull pointer focus off the dock: ask for the keyboard once hovered.
    WlrLayershell.keyboardFocus: acceptsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    property bool acceptsKeyboard: false
    onVisibleChanged: if (!visible) {
        acceptsKeyboard = false;
        dismissed();
    }
    HoverHandler {
        onHoveredChanged: if (hovered && panel.visible)
            panel.acceptsKeyboard = true
    }
    Shortcut {
        sequence: "Escape"
        enabled: panel.visible
        onActivated: panel.visible = false
    }
    anchors.left: !host.vertical || host.leftEdge
    anchors.right: host.vertical && !host.leftEdge
    anchors.bottom: !host.vertical
    anchors.top: host.vertical
    readonly property point tileCenter: visible && dock ? tile.mapToItem(dock.contentItem, tile.width / 2, tile.height / 2) : Qt.point(0, 0)
    margins.left: host.vertical ? host.extent : Math.max(0, Math.min(host.screenWidth - width, (host.screenWidth - (dock?.width ?? 0)) / 2 + tileCenter.x - width / 2))
    margins.right: host.vertical ? host.extent : 0
    margins.bottom: host.vertical ? 0 : host.extent
    margins.top: host.vertical ? Math.max(0, Math.min(host.screenHeight - height, (host.screenHeight - (dock?.height ?? 0)) / 2 + tileCenter.y - height / 2)) : 0
    implicitWidth: Math.min(preferredWidth, host.screenWidth - 16)
    implicitHeight: Math.min(fixedHeight || frame.implicitHeight + 36, maxHeight, host.screenHeight - host.extent - 16)

    GlassSurface {
        id: glassFace
        anchors.fill: parent
        radius: panel.host.panelRadius ?? 14
        ink: panel.host.ink
        background: panel.host.background
        glass: !!panel.host.glass
        glassOpacity: panel.host.glassOpacity ?? 0.5
    }
    ColumnLayout {
        id: frame
        anchors.fill: parent
        anchors.margins: 18
        spacing: 14
        PanelHeader {
            id: header
            ink: panel.ink
            tone: panel.host.accent
            title: panel.title
            subtitle: panel.subtitle
            onCloseRequested: panel.visible = false
        }
        ColumnLayout {
            id: body
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12
        }
    }
}
