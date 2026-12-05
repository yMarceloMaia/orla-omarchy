import QtQuick
import "components"

Item {
    id: tile
    required property bool lightMode
    readonly property real corner: Math.min(width, height) * 0.23

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 2
        radius: tile.corner
        color: "#480e1016"
    }
    Rectangle {
        anchors.fill: parent
        anchors.bottomMargin: 1
        radius: tile.corner
        color: tile.lightMode ? "#d7dbe1" : "#34373e"
        WidgetBevel {}
    }
}
