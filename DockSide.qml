import QtQuick

Item {
    id: side
    anchors.fill: parent
    required property bool vertical
    required property bool leftEdge
    property bool topEdge: false
    required property real radius
    required property color color
    readonly property int thickness: 3

    // Clip the offset face to the exposed side so the dock fill can stay translucent.
    Item {
        width: side.vertical ? side.thickness : side.width
        height: side.vertical ? side.height : side.thickness
        x: side.vertical ? (side.leftEdge ? -width : side.width) : 0
        y: side.vertical ? 0 : side.topEdge ? -height : side.height
        clip: true

        Rectangle {
            width: side.width
            height: side.height
            radius: side.radius
            x: side.vertical && !side.leftEdge ? side.thickness - width : 0
            y: side.vertical || side.topEdge ? 0 : side.thickness - height
            color: side.color
        }
    }
}
