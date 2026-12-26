import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Suggests variables after "{{" in a text field or editor. The field keeps the focus and forwards its keys here.
Popup {
    id: completer
    required property var ui
    required property Item target
    property var names: [] // [{ name, value, from }]
    property string typed: ""
    readonly property var matches: names.filter(row => row.name.toLowerCase().includes(typed.toLowerCase())).slice(0, 40)
    popupType: Popup.Item
    focus: false
    padding: 4
    margins: 6
    width: 290
    height: Math.min(implicitHeight, 190)
    closePolicy: Popup.CloseOnPressOutside

    function look() {
        const before = target.text.slice(Math.max(0, target.cursorPosition - 80), target.cursorPosition);
        const found = /\{\{\s*([\w.$-]*)$/.exec(before);
        typed = found ? found[1] : "";
        if (found && target.activeFocus && !target.readOnly && matches.length) {
            const at = target.positionToRectangle(target.cursorPosition);
            x = at.x;
            y = at.y + at.height + 4;
            list.currentIndex = 0;
            open();
        } else {
            close();
        }
    }
    function accept(name) {
        // Close first: every edit below moves the cursor, which would search again.
        close();
        const at = target.cursorPosition, start = at - typed.length;
        const closed = /^\s*\}\}/.exec(target.text.slice(at, at + 20));
        target.remove(start, at);
        target.insert(start, name + (closed ? "" : "}}"));
        target.cursorPosition = start + name.length + (closed ? closed[0].length : 2);
        // A text field reports typing only; its owner has to hear about this too.
        target.textEdited?.();
    }
    // Returns true when the key was for the list.
    function key(event) {
        if (!opened)
            return false;
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Up)
            list.currentIndex = (list.currentIndex + (event.key === Qt.Key_Down ? 1 : -1) + matches.length) % matches.length;
        else if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Tab].includes(event.key) && !(event.modifiers & Qt.ControlModifier))
            accept(matches[list.currentIndex].name);
        else if (event.key === Qt.Key_Escape)
            close();
        else
            return false;
        event.accepted = true;
        return true;
    }
    background: Rectangle {
        radius: 9
        color: completer.ui.background
        border.color: Qt.alpha(completer.ui.ink, 0.22)
    }
    contentItem: ListView {
        id: list
        implicitHeight: contentHeight
        model: completer.matches
        clip: true
        highlightMoveDuration: 0
        ScrollBar.vertical: ScrollBar {}
        delegate: Rectangle {
            id: entry
            required property var modelData
            width: ListView.view.width
            implicitHeight: 26
            radius: 6
            color: ListView.isCurrentItem ? Qt.alpha(completer.ui.tone, 0.18) : tap.hovered ? Qt.alpha(completer.ui.ink, 0.06) : "transparent"
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 8
                Text {
                    text: entry.modelData.name
                    textFormat: Text.PlainText
                    color: completer.ui.ink
                    font.family: completer.ui.mono
                    font.pixelSize: 12
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: entry.modelData.value || entry.modelData.from
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: completer.ui.faint
                    font.pixelSize: 11
                }
            }
            HoverHandler { id: tap; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: completer.accept(entry.modelData.name) }
        }
    }
}
