import QtQuick
import QtQuick.Layouts

// A quiet group heading: title, optional count, and a hairline to the edge.
RowLayout {
    id: heading
    required property color ink
    property string title
    property int count: 0
    property color countColor: Qt.alpha(ink, 0.36)
    Layout.fillWidth: true
    spacing: 7
    Text {
        text: heading.title
        textFormat: Text.PlainText
        color: Qt.alpha(heading.ink, 0.62)
        font.pixelSize: 12
        font.weight: Font.DemiBold
    }
    Text {
        visible: heading.count > 0
        text: heading.count
        color: heading.countColor
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: Qt.alpha(heading.ink, 0.08)
    }
}
