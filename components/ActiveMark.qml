import QtQuick

// A short bar on the tile edge that faces its open panel: above for a bottom dock, below for a top one, beside for a side dock.
Rectangle {
    id: mark
    required property bool active
    required property color tone
    property bool vertical: false
    property bool leftEdge: false
    property bool topEdge: false
    property real length: active ? Math.min(18, (vertical ? parent.height : parent.width) * 0.42) : 0
    Behavior on length {
        NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
    }
    visible: length > 0.5
    z: 2
    radius: 1.5
    color: tone
    width: vertical ? 3 : length
    height: vertical ? length : 3
    x: vertical ? (leftEdge ? parent.width - width - 2 : 2) : (parent.width - width) / 2
    y: vertical ? (parent.height - height) / 2 : topEdge ? parent.height - height - 2 : 2
}
