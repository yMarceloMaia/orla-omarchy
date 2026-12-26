import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// An editable list of name/value rows, edited in place in the document. The empty last line becomes a row once typed in.
Item {
    id: table
    required property var ui
    required property var service
    property var rows: []
    property var names: []
    property bool fixed: false // names come from elsewhere (path parameters)
    property bool files: false
    property bool secrets: false // rows carry a "secret" mark (variables)
    property bool credentials: true // names such as Authorization hide their value
    property string nameHint: "Name"
    property string valueHint: "Value"
    signal edited
    implicitHeight: list.contentHeight
    onRowsChanged: reload()
    Component.onCompleted: reload()
    function reload() {
        slots.clear();
        for (let at = 0; at < rows.length + (fixed ? 0 : 1); at++)
            slots.append({slot: at});
    }
    function materialize(index) {
        if (index < rows.length)
            return rows[index];
        const row = {name: "", value: "", enabled: true};
        rows.push(row);
        slots.append({slot: index + 1});
        return row;
    }
    function removeAt(index) {
        table.service.drop(rows[index]);
        rows.splice(index, 1);
        slots.remove(index);
        edited();
    }
    ListModel { id: slots }
    ListView {
        id: list
        anchors.fill: parent
        model: slots
        clip: true
        spacing: 2
        reuseItems: false
        cacheBuffer: 4000
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        delegate: RowLayout {
            id: line
            required property int index
            property int tick: 0
            readonly property var row: { tick; return table.rows[index] ?? null; }
            // The row object stays the same while its fields change, so each binding watches the tick itself.
            readonly property bool ghost: !row
            readonly property bool isFile: { tick; return !!row?.file; }
            readonly property bool isSecret: { tick; return !!row?.secret; }
            readonly property bool hidden: { tick; return !!row && !row.file && (table.credentials || table.secrets) && (!!row.secret || table.credentials && Model.isSensitive(row)); }
            width: ListView.view.width - 10
            spacing: 4
            opacity: { tick; return row && row.enabled === false ? 0.5 : 1; }
            function set(key, value) {
                const row = table.materialize(index);
                if (row[key] === value)
                    return;
                row[key] = value;
                tick++;
                table.edited();
            }
            CheckBox {
                id: check
                visible: !table.fixed
                enabled: !line.ghost
                opacity: line.ghost ? 0 : 1
                implicitWidth: 24
                implicitHeight: 30
                padding: 0
                checked: line.row?.enabled !== false
                focusPolicy: Qt.TabFocus
                Accessible.name: "Use " + (line.row?.name || "row")
                onToggled: line.set("enabled", checked)
                indicator: Rectangle {
                    anchors.centerIn: parent
                    width: 16
                    height: 16
                    radius: 5
                    color: check.checked ? Qt.alpha(table.ui.tone, 0.24) : "transparent"
                    border.width: check.visualFocus ? 2 : 1
                    border.color: check.checked || check.visualFocus ? table.ui.tone : table.ui.faint
                    LineIcon {
                        visible: check.checked
                        anchors.centerIn: parent
                        width: 12
                        height: 12
                        name: "check"
                        color: table.ui.tone
                    }
                }
            }
            Field {
                Layout.fillWidth: true
                Layout.preferredWidth: 100
                ui: table.ui
                names: table.names
                bare: line.ghost
                code: !!text
                readOnly: table.fixed
                text: line.row?.name ?? ""
                placeholderText: table.nameHint
                onTextEdited: {
                    line.set("name", text);
                    // A literal typed before its name turned out to be a credential moves to the keyring.
                    if (line.hidden && line.row.value && !Model.isRef(line.row.value) && !Model.hasTemplate(line.row.value))
                        line.set("value", table.service.secretText("", line.row.value));
                }
            }
            Loader {
                id: valueSlot
                Layout.fillWidth: true
                Layout.preferredWidth: 170
                sourceComponent: line.isFile ? filePart : line.hidden ? secretPart : textPart
            }
            Component {
                id: textPart
                Field {
                    ui: table.ui
                    names: table.names
                    bare: line.ghost
                    code: !!text
                    placeholderText: table.valueHint
                    Component.onCompleted: text = line.row?.value ?? ""
                    onTextEdited: line.set("value", text)
                }
            }
            Component {
                id: secretPart
                SecretField {
                    ui: table.ui
                    service: table.service
                    names: table.names
                    name: "Value of " + line.row?.name
                    Component.onCompleted: { value = line.row?.value ?? ""; reload(); }
                    onEdited: value => line.set("value", value)
                }
            }
            Component {
                id: filePart
                FileField {
                    ui: table.ui
                    service: table.service
                    names: table.names
                    Component.onCompleted: value = line.row?.value ?? ""
                    onEdited: value => line.set("value", value)
                }
            }
            IconButton {
                visible: table.files || table.secrets
                enabled: !line.ghost
                opacity: line.ghost ? 0 : 1
                ink: table.ui.ink
                tone: table.ui.tone
                primary: table.files ? line.isFile : line.isSecret
                glyph: table.files ? "folder" : line.isSecret ? "eye-off" : "eye"
                tip: table.files ? (line.isFile ? "Send as text" : "Send a file") : line.isSecret ? "Secret: kept in the keyring" : "Mark as secret"
                onClicked: {
                    if (table.files) {
                        table.service.drop(line.row.value);
                        line.row.value = "";
                        line.set("file", !line.row.file);
                        return;
                    }
                    const row = line.row;
                    if (row.secret && Model.isRef(row.value)) {
                        // Showing it again as plain text is deliberate: the value leaves the keyring for the document.
                        table.service.reveal(row.value, text => {
                            table.service.drop(row.value);
                            row.value = text;
                            line.set("secret", false);
                        });
                        return;
                    }
                    if (!row.secret && row.value && !Model.hasTemplate(row.value))
                        row.value = table.service.secretText("", row.value);
                    line.set("secret", !row.secret);
                }
            }
            IconButton {
                visible: !table.fixed
                enabled: !line.ghost
                opacity: line.ghost ? 0 : 1
                ink: table.ui.ink
                danger: true
                glyph: "close"
                tip: "Remove"
                onClicked: table.removeAt(line.index)
            }
        }
    }
}
