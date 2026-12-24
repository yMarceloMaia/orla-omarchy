import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Code.js" as Code

// A small code editor. A plain TextEdit holds the text, unseen; only the lines on screen are drawn, highlighted, on top of it.
Rectangle {
    id: editor
    required property var ui
    property string language: "text"
    property var names: []
    property bool readOnly: false
    property string name: "Code"
    property string placeholder: ""
    property bool validate: false
    property string problem: ""
    property alias text: edit.text
    property alias finding: findBar.visible
    property bool loading: false
    signal edited(string text)
    radius: 9
    color: Qt.alpha(ui.ink, 0.04)
    border.color: edit.activeFocus ? Qt.alpha(ui.tone, 0.7) : ui.line
    clip: true

    function load(text) {
        loading = true;
        edit.text = text ?? "";
        edit.cursorPosition = 0;
        scroll.contentX = scroll.contentY = 0;
        loading = false;
        check();
    }
    function format() {
        const next = Code.format(edit.text, language);
        if (next === edit.text)
            return;
        const at = edit.cursorPosition;
        edit.selectAll();
        edit.remove(0, edit.length);
        edit.insert(0, next);
        edit.cursorPosition = Math.min(at, edit.length);
    }
    function check() {
        problem = validate && language === "json" ? Code.checkJson(edit.text) : "";
    }
    function focusText() { edit.forceActiveFocus(); }
    function find() {
        findBar.visible = true;
        findField.forceActiveFocus();
        findField.selectAll();
    }
    function next(by) {
        const text = edit.text.toLowerCase(), wanted = findField.text.toLowerCase();
        if (!wanted)
            return;
        let at = by > 0 ? text.indexOf(wanted, edit.selectionEnd) : edit.selectionStart > 0 ? text.lastIndexOf(wanted, edit.selectionStart - 1) : -1;
        if (at < 0)
            at = by > 0 ? text.indexOf(wanted) : text.lastIndexOf(wanted);
        findField.missing = at < 0;
        if (at >= 0)
            edit.select(at, at + wanted.length);
        else
            edit.deselect();
    }
    onLanguageChanged: check()

    // A copy of the text and where its lines begin: reading edit.text rebuilds the whole string each time.
    property string source: ""
    property var starts: [0]
    function measure() {
        const next = [0], text = source = edit.text;
        for (let at = text.indexOf("\n"); at >= 0; at = text.indexOf("\n", at + 1))
            next.push(at + 1);
        starts = next;
    }
    readonly property real lineHeight: edit.contentHeight / Math.max(1, edit.lineCount)
    readonly property int first: Math.max(0, Math.floor((scroll.contentY - edit.topPadding) / lineHeight))
    readonly property int shown: Math.min(starts.length - first, Math.ceil(scroll.height / lineHeight) + 1)

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 1
        spacing: 0
        Rectangle {
            id: findBar
            visible: false
            Layout.fillWidth: true
            implicitHeight: 36
            color: Qt.alpha(editor.ui.ink, 0.05)
            RowLayout {
                anchors.fill: parent
                anchors.margins: 3
                spacing: 2
                Field {
                    id: findField
                    property bool missing: false
                    Layout.fillWidth: true
                    ui: editor.ui
                    placeholderText: "Find"
                    color: missing ? editor.ui.bad : editor.ui.ink
                    onTextEdited: {
                        edit.deselect();
                        edit.cursorPosition = 0;
                        editor.next(1);
                    }
                    Keys.onReturnPressed: event => editor.next(event.modifiers & Qt.ShiftModifier ? -1 : 1)
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
                    Keys.onEscapePressed: {
                        findBar.visible = false;
                        edit.forceActiveFocus();
                    }
                }
                IconButton { ink: editor.ui.ink; glyph: "back"; tip: "Previous (Shift+Enter)"; onClicked: editor.next(-1) }
                IconButton { ink: editor.ui.ink; glyph: "chevron"; tip: "Next (Enter)"; onClicked: editor.next(1) }
                IconButton { ink: editor.ui.ink; glyph: "close"; tip: "Close"; onClicked: findBar.visible = false }
            }
        }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            FontMetrics {
                id: metrics
                font: edit.font
            }
            // Line numbers
            Item {
                id: gutter
                width: metrics.averageCharacterWidth * Math.max(2, String(editor.starts.length).length) + 18
                height: parent.height
                clip: true
                Repeater {
                    model: Math.max(0, editor.shown)
                    Text {
                        required property int index
                        x: 0
                        y: edit.topPadding + (editor.first + index) * editor.lineHeight - scroll.contentY
                        width: gutter.width - 10
                        horizontalAlignment: Text.AlignRight
                        text: editor.first + index + 1
                        color: editor.ui.faint
                        font.family: editor.ui.mono
                        font.pixelSize: 11
                        height: editor.lineHeight
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }
            Flickable {
                id: scroll
                anchors.fill: parent
                anchors.leftMargin: gutter.width
                contentWidth: Math.max(width, edit.implicitWidth + 12)
                contentHeight: Math.max(height, edit.implicitHeight)
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                ScrollBar.horizontal: ScrollBar {}
                function follow() {
                    const at = edit.cursorRectangle;
                    if (at.y < contentY)
                        contentY = Math.max(0, at.y - 4);
                    else if (at.y + at.height > contentY + height)
                        contentY = at.y + at.height - height + 4;
                    if (at.x < contentX + 4)
                        contentX = Math.max(0, at.x - 40);
                    else if (at.x > contentX + width - 16)
                        contentX = at.x - width + 40;
                }
                TextEdit {
                    id: edit
                    width: scroll.contentWidth
                    height: scroll.contentHeight
                    topPadding: 7
                    bottomPadding: 7
                    leftPadding: 2
                    readOnly: editor.readOnly
                    selectByMouse: true
                    selectByKeyboard: true
                    activeFocusOnTab: true
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.NoWrap
                    color: "transparent"
                    selectedTextColor: "transparent"
                    selectionColor: Qt.alpha(editor.ui.tone, 0.32)
                    font.family: editor.ui.mono
                    font.pixelSize: 13
                    Accessible.name: editor.name
                    cursorDelegate: Rectangle {
                        visible: edit.activeFocus && !edit.readOnly
                        width: 1.5
                        color: editor.ui.tone
                    }
                    onTextChanged: {
                        editor.measure();
                        if (editor.loading)
                            return;
                        checkTimer.restart();
                        editor.edited(text);
                        if (completer.item || text.slice(0, cursorPosition).endsWith("{{"))
                            Qt.callLater(suggest);
                    }
                    function suggest() {
                        completer.active = true;
                        completer.item.look();
                    }
                    onCursorRectangleChanged: if (activeFocus || selectedText) scroll.follow()
                    onCursorPositionChanged: if (completer.item?.opened) completer.item.look()
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && !!completer.item?.opened
                    Keys.onPressed: event => {
                        if (completer.item?.key(event) || readOnly)
                            return;
                        const before = text.slice(editor.starts[lineAt(cursorPosition)], cursorPosition);
                        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ControlModifier)) {
                            // Keep the indentation, and open a block between brackets.
                            const pad = /^[ \t]*/.exec(before)[0];
                            const opens = /[\[{(>]\s*$/.test(before) && (editor.language !== "text") && !/\/>\s*$|<\/[^>]*>\s*$/.test(before);
                            const closes = /^\s*[\]})]/.test(text.slice(selectionEnd, selectionEnd + 20));
                            if (selectedText)
                                remove(selectionStart, selectionEnd);
                            insert(cursorPosition, "\n" + pad + (opens ? "  " : ""));
                            if (opens && closes) {
                                const here = cursorPosition;
                                insert(here, "\n" + pad);
                                cursorPosition = here;
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Tab && !event.modifiers) {
                            indent(1);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Backtab) {
                            indent(-1);
                            event.accepted = true;
                        } else if (/^[\]}]$/.test(event.text) && before && !before.trim() && !selectedText) {
                            // A closing bracket alone on its line steps back one level.
                            remove(cursorPosition - Math.min(2, before.length), cursorPosition);
                        }
                    }
                    function lineAt(position) {
                        let low = 0, high = editor.starts.length - 1;
                        while (low < high) {
                            const middle = (low + high + 1) >> 1;
                            editor.starts[middle] <= position ? low = middle : high = middle - 1;
                        }
                        return low;
                    }
                    function indent(by) {
                        const from = lineAt(selectionStart), to = lineAt(Math.max(selectionStart, selectionEnd - 1));
                        if (by > 0 && from === to && !selectedText) {
                            insert(cursorPosition, "  ");
                            return;
                        }
                        for (let at = to; at >= from; at--) {
                            const start = editor.starts[at];
                            if (by > 0)
                                insert(start, "  ");
                            else
                                remove(start, start + /^ {0,2}/.exec(text.slice(start, start + 2))[0].length);
                        }
                    }
                    Repeater {
                        model: Math.max(0, editor.shown)
                        Text {
                            required property int index
                            readonly property int at: editor.first + index
                            x: edit.leftPadding
                            y: edit.topPadding + at * editor.lineHeight
                            text: Code.highlight(editor.source.slice(editor.starts[at], (editor.starts[at + 1] ?? editor.source.length + 1) - 1), editor.language, editor.ui.code)
                            textFormat: Text.StyledText
                            color: editor.ui.ink
                            font: edit.font
                        }
                    }
                    Text {
                        visible: !edit.text && !!editor.placeholder
                        x: edit.leftPadding + 2
                        y: edit.topPadding
                        text: editor.placeholder
                        textFormat: Text.PlainText
                        color: editor.ui.faint
                        font: edit.font
                    }
                    Loader {
                        id: completer
                        active: false
                        sourceComponent: Completer {
                            ui: editor.ui
                            target: edit
                            names: editor.names
                        }
                    }
                }
            }
        }
        Text {
            visible: !!editor.problem
            Layout.fillWidth: true
            Layout.margins: 6
            text: editor.problem
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: editor.ui.bad
            font.pixelSize: 12
        }
    }
    Timer {
        id: checkTimer
        interval: 350
        onTriggered: editor.check()
    }
}
