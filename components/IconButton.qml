import QtQuick
import QtQuick.Controls.Basic

// Compact action: an icon, optionally with a label. Icon-only buttons name themselves through `tip`.
ToolButton {
    id: button
    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
    required property color ink
    required property string glyph
    property color tone: ink
    property string label: ""
    property string tip: ""
    property bool primary: false
    property bool danger: false
    readonly property color dangerColor: Qt.rgba(0.92, 0.36, 0.36, 1)
    readonly property color foreground: !enabled ? Qt.alpha(ink, 0.35) : danger && hovered ? dangerColor : primary ? tone : Qt.alpha(ink, hovered ? 0.95 : 0.72)
    text: label
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    implicitHeight: 28
    implicitWidth: label ? implicitContentWidth + leftPadding + rightPadding : 28
    leftPadding: label ? 8 : 0
    rightPadding: label ? 10 : 0
    Accessible.name: label || tip
    ToolTip.visible: !!tip && hovered && !label
    ToolTip.delay: 450
    ToolTip.text: tip
    contentItem: Item {
        implicitWidth: row.implicitWidth
        implicitHeight: 16
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 6
            LineIcon {
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                name: button.glyph
                color: button.foreground
            }
            Text {
                visible: !!button.label
                anchors.verticalCenter: parent.verticalCenter
                text: button.label
                textFormat: Text.PlainText
                color: button.foreground
                font.pixelSize: 12
                font.weight: Font.Medium
            }
        }
    }
    background: Rectangle {
        radius: 7
        color: button.primary ? Qt.alpha(button.tone, button.down ? 0.28 : button.hovered ? 0.21 : 0.13)
                              : Qt.alpha(button.danger && button.hovered ? button.dangerColor : button.ink, button.down ? 0.16 : button.hovered ? 0.09 : 0)
        border.width: button.visualFocus ? 1.5 : 0
        border.color: button.tone
    }
}
