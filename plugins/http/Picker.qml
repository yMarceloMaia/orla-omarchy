import QtQuick
import QtQuick.Controls.Basic
import "../../components"

// A dropdown button over Choices.
ToolButton {
    id: picker
    required property var ui
    property var options: []
    property string current: ""
    property string placeholder: "Choose…"
    property string name: ""
    property color textColor: ui.ink
    property bool bold: false
    property bool boxed: true
    property int menuWidth: Math.max(180, width)
    readonly property var option: options.find(option => option.id === current) ?? null
    signal picked(string id)
    implicitHeight: 30
    implicitWidth: label.implicitWidth + (dot.visible ? 15 : 0) + 34
    leftPadding: 10
    rightPadding: 8
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    Accessible.name: (name ? name + ": " : "") + (option?.label ?? placeholder)
    onClicked: menu.open()
    Keys.onDownPressed: menu.open()
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: 8
        color: Qt.alpha(picker.ui.ink, picker.down || menu.opened ? 0.13 : picker.hovered ? 0.09 : picker.boxed ? 0.055 : 0)
        border.width: picker.visualFocus ? 1.5 : 0
        border.color: picker.ui.tone
    }
    contentItem: Item {
        Rectangle {
            id: dot
            visible: !!picker.option?.color
            anchors.verticalCenter: parent.verticalCenter
            width: 8
            height: 8
            radius: 4
            color: picker.option?.color || "transparent"
        }
        Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            x: dot.visible ? 15 : 0
            width: Math.min(implicitWidth, parent.width - x - 16)
            text: picker.option?.short ?? picker.option?.label ?? picker.placeholder
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: picker.option ? picker.textColor : picker.ui.muted
            font.pixelSize: 13
            font.weight: picker.bold ? Font.Bold : Font.Medium
        }
        LineIcon {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 11
            height: 11
            name: "chevron-down"
            color: picker.ui.faint
        }
    }
    Choices {
        id: menu
        ui: picker.ui
        y: picker.height + 4
        width: picker.menuWidth
        options: picker.options
        current: picker.current
        onPicked: id => picker.picked(id)
    }
}
