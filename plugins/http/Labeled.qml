import QtQuick
import QtQuick.Layouts

// A form row: a label on the left, one control on the right.
RowLayout {
    id: form
    required property var ui
    property string label
    property string hint: ""
    default property alias content: slot.data
    Layout.fillWidth: true
    spacing: 12
    Text {
        Layout.preferredWidth: 130
        Layout.alignment: Qt.AlignTop
        Layout.topMargin: 7
        text: form.label
        textFormat: Text.PlainText
        color: form.ui.muted
        font.pixelSize: 13
        wrapMode: Text.WordWrap
    }
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 4
        RowLayout {
            id: slot
            Layout.fillWidth: true
            spacing: 6
        }
        Text {
            visible: !!form.hint
            Layout.fillWidth: true
            text: form.hint
            textFormat: Text.PlainText
            color: form.ui.faint
            font.pixelSize: 11
            wrapMode: Text.WordWrap
        }
    }
}
