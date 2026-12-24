import QtQuick
import QtQuick.Controls.Basic

// A text field that completes {{variables}}.
TextField {
    id: field
    required property var ui
    property var names: []
    property string name: ""
    property bool bare: false
    property bool code: false
    implicitHeight: 30
    leftPadding: 9
    rightPadding: 9
    verticalAlignment: TextInput.AlignVCenter
    color: enabled ? ui.ink : ui.muted
    placeholderTextColor: ui.faint
    selectByMouse: true
    selectionColor: Qt.alpha(ui.tone, 0.35)
    selectedTextColor: ui.ink
    font.pixelSize: 13
    font.family: code ? ui.mono : Qt.application.font.family
    Accessible.name: name || placeholderText
    background: Rectangle {
        radius: 8
        color: field.bare && !field.activeFocus ? (field.hovered ? Qt.alpha(field.ui.ink, 0.04) : "transparent") : Qt.alpha(field.ui.ink, field.activeFocus ? 0.08 : 0.055)
        border.color: field.activeFocus ? Qt.alpha(field.ui.tone, 0.8) : "transparent"
    }
    onTextEdited: if (completer.item || text.includes("{{")) {
        completer.active = true;
        completer.item.look();
    }
    onCursorPositionChanged: if (completer.item?.opened)
        completer.item.look()
    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && !!completer.item?.opened
    Keys.onPressed: event => completer.item?.key(event)
    Loader {
        id: completer
        active: false
        sourceComponent: Completer {
            ui: field.ui
            target: field
            names: field.names
        }
    }
}
