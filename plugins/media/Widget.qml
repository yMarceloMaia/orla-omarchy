import QtQuick
import Quickshell
import Quickshell.Wayland
import "../../components"

MediaTile {
    id: widget

    raisedFill: host.cfg.tileFill === "raised"
    required property var host
    readonly property bool keepOpen: playerPanel.visible

    edge: host.edge
    ink: host.ink
    surface: host.surface
    flat: host.flatTiles === true
    readonly property bool manualIconOnly: host.preference("iconOnly", false)
    readonly property int dockExtraWidth: manualIconOnly ? 0 : 203
    iconOnly: manualIconOnly || host.compact === true
    compact: iconOnly || host.vertical
    accent: host.accent
    shown: host.shown
    active: playerPanel.visible
    vertical: host.vertical
    leftEdge: host.leftEdge
    topEdge: host.topEdge === true
    Accessible.name: Tr.t("Media Player")

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: widget.host.savePreference("iconOnly", !widget.manualIconOnly)
    }

    // Slim hides the original tile. Listen on its visible loader instead.
    TapHandler {
        parent: widget.host
        enabled: widget.iconOnly && widget.shown
        acceptedButtons: Qt.LeftButton
        onTapped: playerPanel.visible = true
    }

    HoverHandler {
        id: iconHover
        parent: widget.host
        cursorShape: Qt.PointingHandCursor
        enabled: widget.iconOnly
    }

    Timer {
        interval: 250
        running: widget.iconOnly && widget.shown && iconHover.hovered && !playerPanel.visible
        onTriggered: playerPanel.visible = true
    }

    Timer {
        interval: 320
        running: playerPanel.visible && !iconHover.hovered && !panelHover.hovered
        onTriggered: playerPanel.visible = false
    }

    onIconOnlyChanged: if (!iconOnly)
        playerPanel.visible = false
    onShownChanged: if (!shown)
        playerPanel.visible = false

    PopupWindow {
        id: playerPanel

        visible: false
        color: "transparent"
        anchor.item: widget.host
        anchor.edges: widget.host.vertical ? (widget.host.leftEdge ? Edges.Right : Edges.Left) : widget.host.topEdge ? Edges.Bottom : Edges.Top
        anchor.gravity: anchor.edges
        implicitWidth: playerCard.width
        implicitHeight: playerCard.height

        MediaTile {
            id: playerCard
            raisedFill: widget.raisedFill

            edge: Math.max(50, widget.edge)
            ink: widget.ink
            surface: widget.host.glass ? Qt.alpha(widget.host.background, widget.host.glassOpacity ?? 0.72) : widget.host.background
            radius: widget.host.panelRadius ?? Math.min(12, edge / 4)
            compact: false
            accent: widget.accent
            shown: playerPanel.visible
            enabled: playerPanel.visible

            HoverHandler {
                id: panelHover
            }
        }
    }
}
