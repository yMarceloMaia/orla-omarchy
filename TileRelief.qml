import QtQuick
import "components"

Rectangle {
    id: tile
    required property color surface
    required property color ink
    radius: Math.min(width, height) * 0.23
    color: Qt.tint(surface, Qt.alpha(ink, 0.04))
    border.color: Qt.alpha(ink, 0.18)
    WidgetBevel { ink: tile.ink }
}
