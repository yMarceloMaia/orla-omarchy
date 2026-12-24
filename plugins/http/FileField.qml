import QtQuick
import QtQuick.Layouts
import "../../components"

// A path, typed or chosen.
RowLayout {
    id: file
    required property var ui
    required property var service
    property string value: ""
    property var names: []
    property string placeholder: "Path to a file"
    signal edited(string value)
    spacing: 4
    onValueChanged: if (field.text !== value) field.text = value
    Field {
        id: field
        Layout.fillWidth: true
        ui: file.ui
        names: file.names
        code: !!text
        placeholderText: file.placeholder
        onTextEdited: file.edited(file.value = text)
    }
    IconButton {
        ink: file.ui.ink
        glyph: "folder"
        tip: "Choose a file…"
        onClicked: file.service.pickFile(path => file.edited(file.value = path))
    }
}
