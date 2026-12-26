import QtQuick

// A line to drag between two panes. A double click turns the split around where that applies.
Item {
    id: divider
    required property var ui
    property bool flat: false
    signal grabbed
    signal moved(real by)
    signal flipped
    implicitWidth: flat ? 40 : 21
    implicitHeight: flat ? 13 : 40
    Rectangle {
        anchors.centerIn: parent
        width: divider.flat ? parent.width : 1
        height: divider.flat ? 1 : parent.height
        color: Qt.alpha(divider.ui.ink, area.containsMouse || area.pressed ? 0.35 : 0.1)
    }
    Rectangle {
        anchors.centerIn: parent
        width: divider.flat ? 34 : 3
        height: divider.flat ? 3 : 34
        radius: 1.5
        color: Qt.alpha(area.containsMouse || area.pressed ? divider.ui.tone : divider.ui.ink, area.containsMouse || area.pressed ? 0.9 : 0.25)
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: divider.flat ? Qt.SplitVCursor : Qt.SplitHCursor
        property real start: 0
        // Scene coordinates: the divider moves under the pointer while dragging.
        function place(mouse) { const at = mapToItem(null, mouse.x, mouse.y); return divider.flat ? at.y : at.x; }
        onPressed: mouse => {
            start = place(mouse);
            divider.grabbed();
        }
        onPositionChanged: mouse => { if (pressed) divider.moved(place(mouse) - start); }
        onDoubleClicked: divider.flipped()
    }
}
