import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"

// Values to save from a response, and assertions about it.
ScrollView {
    id: editor
    required property var ui
    required property var service
    required property var item
    property var names: []
    signal edited
    signal resized
    contentWidth: availableWidth
    clip: true
    property int tick: 0
    function add(list, row) {
        list.push(row);
        tick++;
        edited();
        resized();
    }
    function removeAt(list, index) {
        list.splice(index, 1);
        tick++;
        edited();
        resized();
    }
    ColumnLayout {
        width: editor.availableWidth
        spacing: 8
        SectionLabel { ink: editor.ui.ink; title: "Save from the response"; count: { editor.tick; return editor.item.extract.length; } }
        Text {
            visible: { editor.tick; return !editor.item.extract.length; }
            Layout.fillWidth: true
            text: "Keep a value for later requests, such as the token of a login: JSON path data.token into {{accessToken}}."
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: editor.ui.faint
            font.pixelSize: 12
        }
        Repeater {
            model: { editor.tick; return editor.item.extract.length; }
            RowLayout {
                id: rule
                required property int index
                readonly property var row: editor.item.extract[index] ?? {}
                Layout.fillWidth: true
                spacing: 4
                Picker {
                    ui: editor.ui
                    implicitWidth: 104
                    current: rule.row.source ?? "json"
                    options: [{id: "json", label: "JSON path"}, {id: "header", label: "Header"}, {id: "cookie", label: "Cookie"}, {id: "regex", label: "Pattern"}, {id: "body", label: "Whole body"}]
                    onPicked: id => { rule.row.source = id; current = id; editor.edited(); }
                }
                Field {
                    Layout.fillWidth: true
                    ui: editor.ui
                    code: !!text
                    placeholderText: "data.token"
                    text: rule.row.path ?? ""
                    onTextEdited: { rule.row.path = text; editor.edited(); }
                }
                Text { text: "→"; color: editor.ui.muted; font.pixelSize: 13 }
                Field {
                    Layout.preferredWidth: 120
                    ui: editor.ui
                    code: !!text
                    placeholderText: "variable"
                    text: rule.row.name ?? ""
                    onTextEdited: { rule.row.name = text.trim(); editor.edited(); }
                }
                Picker {
                    ui: editor.ui
                    implicitWidth: 112
                    current: rule.row.scope ?? "environment"
                    options: [{id: "environment", label: "Environment"}, {id: "collection", label: "Collection"}, {id: "workspace", label: "Workspace"}]
                    onPicked: id => { rule.row.scope = id; current = id; editor.edited(); }
                }
                IconButton {
                    property bool on: rule.row.secret !== false
                    ink: editor.ui.ink
                    tone: editor.ui.tone
                    primary: on
                    glyph: on ? "eye-off" : "eye"
                    tip: on ? "Secret: kept in the keyring" : "Stored as plain text"
                    onClicked: { on = !on; rule.row.secret = on; editor.edited(); }
                }
                IconButton { ink: editor.ui.ink; danger: true; glyph: "close"; tip: "Remove"; onClicked: editor.removeAt(editor.item.extract, rule.index) }
            }
        }
        IconButton {
            ink: editor.ui.ink
            tone: editor.ui.tone
            glyph: "plus"
            label: "Save a value"
            onClicked: editor.add(editor.item.extract, {source: "json", path: "", name: "", scope: "environment", secret: true, enabled: true})
        }
        SectionLabel { Layout.topMargin: 8; ink: editor.ui.ink; title: "Assertions"; count: { editor.tick; return editor.item.assertions.length; } }
        Repeater {
            model: { editor.tick; return editor.item.assertions.length; }
            RowLayout {
                id: test
                required property int index
                readonly property var row: editor.item.assertions[index] ?? {}
                property string source: row.source ?? "status"
                property string op: row.op ?? "eq"
                Layout.fillWidth: true
                spacing: 4
                Picker {
                    ui: editor.ui
                    implicitWidth: 104
                    current: test.source
                    options: [{id: "status", label: "Status"}, {id: "time", label: "Time (ms)"}, {id: "size", label: "Size (bytes)"}, {id: "json", label: "JSON path"}, {id: "header", label: "Header"}, {id: "cookie", label: "Cookie"}, {id: "body", label: "Body"}]
                    onPicked: id => { test.row.source = id; test.source = id; editor.edited(); }
                }
                Field {
                    visible: ["json", "header", "cookie"].includes(test.source)
                    Layout.fillWidth: true
                    ui: editor.ui
                    code: !!text
                    placeholderText: test.source === "json" ? "data.items[0].id" : "name"
                    text: test.row.path ?? ""
                    onTextEdited: { test.row.path = text; editor.edited(); }
                }
                Picker {
                    ui: editor.ui
                    implicitWidth: 112
                    current: test.op
                    options: [{id: "eq", label: "equals"}, {id: "ne", label: "is not"}, {id: "lt", label: "less than"}, {id: "gt", label: "greater than"}, {id: "contains", label: "contains"}, {id: "matches", label: "matches"},
                        {id: "type", label: "is of type"}, {id: "exists", label: "exists"}, {id: "missing", label: "is missing"}]
                    onPicked: id => { test.row.op = id; test.op = id; editor.edited(); }
                }
                Field {
                    visible: !["exists", "missing"].includes(test.op)
                    Layout.fillWidth: true
                    ui: editor.ui
                    names: editor.names
                    code: !!text
                    placeholderText: "value"
                    text: test.row.value ?? ""
                    onTextEdited: { test.row.value = text; editor.edited(); }
                }
                Item { visible: ["exists", "missing"].includes(test.op); Layout.fillWidth: true }
                IconButton { ink: editor.ui.ink; danger: true; glyph: "close"; tip: "Remove"; onClicked: editor.removeAt(editor.item.assertions, test.index) }
            }
        }
        IconButton {
            ink: editor.ui.ink
            tone: editor.ui.tone
            glyph: "plus"
            label: "Add an assertion"
            onClicked: editor.add(editor.item.assertions, {source: "status", path: "", op: "eq", value: "200", enabled: true})
        }
    }
}
