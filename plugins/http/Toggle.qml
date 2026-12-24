import QtQuick
import QtQuick.Controls.Basic

Switch {
    id: toggle
    required property var ui
    property string name: ""
    implicitHeight: 30
    implicitWidth: 40
    padding: 0
    Accessible.name: name
    indicator: Rectangle {
        y: (toggle.height - height) / 2
        width: 36
        height: 20
        radius: 10
        color: toggle.checked ? Qt.alpha(toggle.ui.tone, 0.75) : Qt.alpha(toggle.ui.ink, 0.16)
        border.width: toggle.visualFocus ? 2 : 0
        border.color: toggle.ui.ink
        Rectangle {
            x: toggle.checked ? 18 : 2
            y: 2
            width: 16
            height: 16
            radius: 8
            color: toggle.checked ? toggle.ui.background : toggle.ui.muted
            Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
}
