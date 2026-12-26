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
    // A full-screen surface, input only over the card: window and screen coordinates are then the same,
    // which panels of Omarchy's bar widgets hosted inside rely on to place themselves.
    property bool fullSurface: false
    readonly property rect cardRect: Qt.rect(card.x, card.y, card.width, card.height)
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
    anchors.left: fullSurface || !host.vertical || host.leftEdge
    anchors.right: fullSurface || (host.vertical && !host.leftEdge)
    anchors.bottom: fullSurface || (!host.vertical && !host.topEdge)
    anchors.top: fullSurface || host.vertical || host.topEdge
    readonly property point tileCenter: visible && dock ? tile.mapToItem(dock.contentItem, tile.width / 2, tile.height / 2) : Qt.point(0, 0)
    readonly property int cardWidth: Math.min(preferredWidth, host.screenWidth - 16)
    readonly property int cardHeight: Math.min(fixedHeight || frame.implicitHeight + 36, maxHeight, host.screenHeight - host.extent - 16)
    // Where the card sits on screen: beside its tile, against the dock.
    readonly property int cardX: host.vertical ? (host.leftEdge ? host.extent : host.screenWidth - host.extent - cardWidth)
        : Math.max(0, Math.min(host.screenWidth - cardWidth, (host.screenWidth - (dock?.width ?? 0)) / 2 + tileCenter.x - cardWidth / 2))
    readonly property int cardY: host.vertical ? Math.max(0, Math.min(host.screenHeight - cardHeight, (host.screenHeight - (dock?.height ?? 0)) / 2 + tileCenter.y - cardHeight / 2))
        : host.topEdge ? host.extent : host.screenHeight - host.extent - cardHeight
    margins.left: fullSurface ? 0 : host.vertical ? host.extent : cardX
    margins.right: fullSurface ? 0 : host.vertical ? host.extent : 0
    margins.bottom: fullSurface ? 0 : host.vertical || host.topEdge ? 0 : host.extent
    margins.top: fullSurface ? 0 : host.vertical || host.topEdge ? cardY : 0
    implicitWidth: cardWidth
    implicitHeight: cardHeight
    mask: fullSurface ? cardRegion : null
    Region { id: cardRegion; item: card }

    Item {
        id: card
        x: panel.fullSurface ? panel.cardX : 0
        y: panel.fullSurface ? panel.cardY : 0
        width: panel.fullSurface ? panel.cardWidth : panel.width
        height: panel.fullSurface ? panel.cardHeight : panel.height
    GlassSurface {
        id: glassFace
        anchors.fill: parent
        radius: panel.host.panelRadius ?? 14
        ink: panel.host.ink
        background: panel.host.background
        glass: !!panel.host.glass
        glassOpacity: panel.host.glassOpacity ?? 0.72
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
}
