import QtQuick
import "components"

Item {
    id: tile
    required property color surface
    required property color ink
    readonly property real corner: Math.min(width, height) * 0.23

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 2
        radius: tile.corner
        color: Qt.alpha(Qt.darker(tile.surface, 2.5), 0.36)
    }
    Rectangle {
        anchors.fill: parent
        anchors.bottomMargin: 1
        radius: tile.corner
        color: Qt.tint(tile.surface, Qt.alpha(tile.ink, 0.04))
        WidgetBevel { ink: tile.ink }
    }
}
