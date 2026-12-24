import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"

// One modal for names, confirmations, saving and importing. ask({ title, note, confirm, danger, value, hint, long, options, option, toggle, extra, done(value, option, toggled) }).
Popup {
    id: prompt
    required property var ui
    property var question: ({})
    parent: Overlay.overlay
    anchors.centerIn: parent
    popupType: Popup.Item
    modal: true
    focus: true
    width: Math.min(question.long !== undefined ? 560 : 420, (parent?.width ?? 500) - 24)
    padding: 18
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    Overlay.modal: Rectangle { color: "#66000000" }
    function ask(next) {
        question = next;
        field.text = next.value ?? "";
        area.text = next.long ?? "";
        choice.current = next.option ?? "";
        check.checked = false;
        open();
        if (next.value !== undefined) {
            field.forceActiveFocus();
            field.selectAll();
        } else if (next.long !== undefined) {
            area.forceActiveFocus();
        } else {
            // A confirmation starts on Cancel.
            cancel.forceActiveFocus();
        }
    }
    function accept() {
        const text = question.long !== undefined ? area.text : field.text.trim();
        if (question.value !== undefined && !text)
            return;
        const done = question.done;
        close();
        done?.(text, choice.current, check.checked);
    }
    background: Rectangle {
        radius: 14
        color: prompt.ui.background
        border.color: Qt.alpha(prompt.ui.ink, 0.22)
    }
    contentItem: ColumnLayout {
        spacing: 12
        Text { Layout.fillWidth: true; text: prompt.question.title ?? ""; textFormat: Text.PlainText; wrapMode: Text.WordWrap; color: prompt.ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
        Text { visible: !!text; Layout.fillWidth: true; text: prompt.question.note ?? ""; textFormat: Text.PlainText; wrapMode: Text.WordWrap; color: prompt.ui.muted; font.pixelSize: 13 }
        Field {
            id: field
            visible: prompt.question.value !== undefined
            Layout.fillWidth: true
            ui: prompt.ui
            placeholderText: prompt.question.hint ?? "Name"
            onAccepted: prompt.accept()
        }
        ScrollView {
            visible: prompt.question.long !== undefined
            Layout.fillWidth: true
            Layout.preferredHeight: 190
            contentWidth: availableWidth
            background: Rectangle { radius: 9; color: prompt.ui.field; border.color: area.activeFocus ? Qt.alpha(prompt.ui.tone, 0.7) : "transparent" }
            TextArea {
                id: area
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.WrapAnywhere
                selectByMouse: true
                color: prompt.ui.ink
                placeholderText: prompt.question.hint ?? ""
                placeholderTextColor: prompt.ui.faint
                font.family: prompt.ui.mono
                font.pixelSize: 12
                background: null
                Accessible.name: prompt.question.title ?? ""
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return && event.modifiers & Qt.ControlModifier) {
                        prompt.accept();
                        event.accepted = true;
                    }
                }
            }
        }
        RowLayout {
            visible: !!prompt.question.options
            spacing: 10
            Text { text: prompt.question.optionLabel ?? "Save in"; color: prompt.ui.muted; font.pixelSize: 13 }
            Picker { id: choice; Layout.fillWidth: true; ui: prompt.ui; options: prompt.question.options ?? []; onPicked: id => current = id }
        }
        RowLayout {
            visible: !!prompt.question.toggle
            spacing: 10
            Toggle { id: check; ui: prompt.ui; name: prompt.question.toggle ?? "" }
            Text { Layout.fillWidth: true; text: prompt.question.toggle ?? ""; wrapMode: Text.WordWrap; color: prompt.ui.muted; font.pixelSize: 13 }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 6
            IconButton {
                visible: !!prompt.question.extra
                ink: prompt.ui.ink
                glyph: prompt.question.extra?.glyph ?? "folder"
                label: prompt.question.extra?.label ?? ""
                onClicked: {
                    const run = prompt.question.extra.done;
                    prompt.close();
                    run(choice.current);
                }
            }
            Item { Layout.fillWidth: true }
            IconButton { id: cancel; ink: prompt.ui.ink; glyph: "close"; label: "Cancel"; Keys.onReturnPressed: clicked(); onClicked: prompt.close() }
            IconButton { ink: prompt.ui.ink; tone: prompt.question.danger ? prompt.ui.bad : prompt.ui.tone; primary: true; glyph: "check"; label: prompt.question.confirm ?? "Save"; Keys.onReturnPressed: clicked(); onClicked: prompt.accept() }
        }
    }
}
