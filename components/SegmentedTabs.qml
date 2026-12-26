import QtQuick
import QtQuick.Controls.Basic

// A segmented control: one track, one sliding highlight under the current tab.
Rectangle {
    id: tabs
    required property color ink
    required property color tone
    required property var model // [{ id, label, count? }]
    required property string current
    property bool motion: true
    signal picked(string id)
    readonly property int currentIndex: Math.max(0, model.findIndex(tab => tab.id === current))
    readonly property Item currentItem: repeater.count > currentIndex ? repeater.itemAt(currentIndex) : null
    implicitWidth: row.implicitWidth + 6
    implicitHeight: 32
    radius: 9
    color: Qt.alpha(ink, 0.055)
    Rectangle {
        y: 3
        height: parent.height - 6
        x: (tabs.currentItem?.x ?? 0) + 3
        width: tabs.currentItem?.width ?? 0
        radius: 7
        color: Qt.tint(Qt.alpha(tabs.ink, 0.07), Qt.alpha(tabs.tone, 0.16))
        border.color: Qt.alpha(tabs.tone, 0.22)
        Behavior on x {
            enabled: tabs.motion
            NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
        }
        Behavior on width {
            enabled: tabs.motion
            NumberAnimation { duration: 170; easing.type: Easing.OutCubic }
        }
    }
    Row {
        id: row
        x: 3
        y: 3
        height: parent.height - 6
        Repeater {
            id: repeater
            model: tabs.model
            delegate: ToolButton {
                id: tab
                HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                required property var modelData
                readonly property bool selected: modelData.id === tabs.current
                height: row.height
                leftPadding: 12
                rightPadding: 12
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: modelData.label + (modelData.count !== undefined ? ", " + modelData.count : "")
                Accessible.role: Accessible.PageTab
                onClicked: tabs.picked(modelData.id)
                contentItem: Row {
                    spacing: 6
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: tab.modelData.label
                        textFormat: Text.PlainText
                        color: tab.selected ? tabs.ink : Qt.alpha(tabs.ink, tab.hovered ? 0.85 : 0.62)
                        font.pixelSize: 13
                        font.weight: tab.selected ? Font.DemiBold : Font.Medium
                    }
                    Text {
                        visible: tab.modelData.count !== undefined
                        anchors.verticalCenter: parent.verticalCenter
                        text: tab.modelData.count ?? ""
                        textFormat: Text.PlainText
                        color: tab.selected ? tabs.tone : Qt.alpha(tabs.ink, 0.45)
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        font.features: { "tnum": 1 }
                    }
                }
                background: Rectangle {
                    radius: 7
                    color: "transparent"
                    border.width: tab.visualFocus ? 1.5 : 0
                    border.color: tabs.tone
                }
            }
        }
    }
}
