import QtQuick
import QtQuick.Layouts

// The head of every widget panel: an optional mark, the title, a status line, icon actions, and Close.
RowLayout {
    id: header
    required property color ink
    property color tone: ink
    property string title
    property string subtitle
    property color subtitleColor: Qt.alpha(ink, 0.66)
    property bool closable: true
    property alias leading: leadingSlot.data
    property alias actions: actionSlot.data
    signal closeRequested
    Layout.fillWidth: true
    spacing: 10
    Row {
        id: leadingSlot
        visible: children.length > 0
        Layout.alignment: Qt.AlignVCenter
        spacing: 6
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        spacing: 1
        Text {
            Layout.fillWidth: true
            text: header.title
            textFormat: Text.PlainText
            color: header.ink
            font.pixelSize: 18
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        Text {
            Layout.fillWidth: true
            visible: !!text
            text: header.subtitle
            textFormat: Text.PlainText
            color: header.subtitleColor
            font.pixelSize: 12
            elide: Text.ElideRight
        }
    }
    RowLayout {
        id: actionSlot
        Layout.alignment: Qt.AlignVCenter
        spacing: 2
    }
    IconButton {
        visible: header.closable
        Layout.alignment: Qt.AlignVCenter
        ink: header.ink
        tone: header.tone
        glyph: "close"
        tip: Tr.t("Close")
        onClicked: header.closeRequested()
    }
}
