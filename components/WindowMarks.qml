import QtQuick

// What an app has open, under its icon: a filled mark for windows on screen, a hollow one for minimized windows, and
// both side by side when it has some of each.
Row {
    id: marks
    property bool open: false
    property bool minimized: false
    required property color ink
    // The layout's mark: a dot, or a dash where there is room for one.
    property int length: 4
    spacing: 3
    Rectangle {
        visible: marks.open
        anchors.verticalCenter: parent.verticalCenter
        width: marks.length
        height: 4
        radius: 2
        color: marks.ink
    }
    Rectangle {
        visible: marks.minimized
        width: Math.max(6, marks.length)
        height: 5
        radius: 2.5
        color: "transparent"
        border.width: 1.2
        border.color: Qt.alpha(marks.ink, 0.85)
    }
}
