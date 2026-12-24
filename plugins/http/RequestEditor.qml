import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// Everything a request sends, one section at a time.
ColumnLayout {
    id: editor
    required property var ui
    required property var service
    required property var item
    property int tick: 0
    property string section: "params"
    readonly property string kind: { tick; service.rev; return item?.kind ?? "http"; }
    readonly property var names: { service.rev; return Model.variables(service.doc, item); }
    // Objects are edited in place, so what depends on a field reads that field here, not through the object.
    readonly property string bodyType: { tick; return item?.body.type ?? "none"; }
    spacing: 10
    function edited() { service.touch(); }
    function redraw() { tick++; }
    function format() { part.item?.formatText?.(); }
    function find() { part.item?.findText?.(); }
    // "2" when there are rows in use, for the section tabs.
    function count(rows) { return (rows ?? []).filter(row => row.enabled !== false && row.name).length || undefined; }
    readonly property var sections: {
        tick;
        const paths = Model.pathNames(item?.url).length;
        const list = [{id: "params", label: "Params", count: (count(item?.params) ?? 0) + paths || undefined}];
        if (kind !== "ws")
            list.push({id: "body", label: kind === "graphql" ? "Query" : "Body"});
        list.push({id: "headers", label: "Headers", count: count(item?.headers)}, {id: "auth", label: "Auth"});
        if (kind === "http" || kind === "graphql")
            list.push({id: "checks", label: "Tests", count: ((item?.assertions ?? []).length + (item?.extract ?? []).length) || undefined}, {id: "scripts", label: "Scripts"});
        list.push({id: "settings", label: "Settings"});
        return list;
    }
    onSectionsChanged: if (!sections.some(entry => entry.id === section)) section = sections[0].id
    function pick(at) { if (sections[at]) section = sections[at].id; }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Flickable {
            Layout.fillWidth: true
            implicitHeight: tabs.implicitHeight
            contentWidth: tabs.implicitWidth
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            SegmentedTabs {
                id: tabs
                ink: editor.ui.ink
                tone: editor.ui.tone
                current: editor.section
                model: editor.sections
                onPicked: id => editor.section = id
            }
        }
        Picker {
            ui: editor.ui
            name: "Request type"
            boxed: false
            menuWidth: 200
            current: editor.kind
            options: [{id: "http", label: "HTTP"}, {id: "graphql", label: "GraphQL"}, {id: "ws", label: "WebSocket"}, {id: "sse", label: "Server-sent events", short: "SSE"}]
            onPicked: id => {
                editor.item.kind = id;
                editor.redraw();
                editor.service.changed();
                if (id === "graphql")
                    editor.section = "body";
            }
        }
    }
    Loader {
        id: part
        Layout.fillWidth: true
        Layout.fillHeight: true
        sourceComponent: ({params: paramsPart, body: editor.kind === "graphql" ? graphPart : bodyPart, headers: headersPart, auth: authPart, checks: checksPart, scripts: scriptsPart, settings: settingsPart})[editor.section]
    }

    Component {
        id: paramsPart
        ColumnLayout {
            spacing: 8
            SectionLabel {
                visible: paths.visible
                ink: editor.ui.ink
                title: "Path"
            }
            Rows {
                id: paths
                visible: rows.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(130, rows.length * 32)
                ui: editor.ui
                service: editor.service
                names: editor.names
                fixed: true
                rows: { editor.tick; return editor.item.pathParams.slice(); }
                onEdited: editor.edited()
            }
            SectionLabel {
                visible: paths.visible
                ink: editor.ui.ink
                title: "Query"
            }
            Rows {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ui: editor.ui
                service: editor.service
                names: editor.names
                nameHint: "Query parameter"
                rows: editor.item.params
                onEdited: editor.edited()
            }
        }
    }
    Component {
        id: headersPart
        ColumnLayout {
            spacing: 8
            Rows {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ui: editor.ui
                service: editor.service
                names: editor.names
                nameHint: "Header"
                rows: editor.item.headers
                onEdited: editor.edited()
            }
            Text {
                Layout.fillWidth: true
                text: {
                    editor.service.rev;
                    const above = [editor.service.doc, editor.service.environment, ...Model.chain(editor.service.doc, editor.item)].filter(Boolean)
                        .reduce((names, level) => names.concat((level.headers ?? []).filter(row => row.enabled !== false && row.name).map(row => row.name)), []);
                    return (above.length ? "Also sent: " + [...new Set(above)].join(", ") + ". " : "") + "A header with an empty value is not sent.";
                }
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: editor.ui.faint
                font.pixelSize: 11
            }
        }
    }
    Component {
        id: bodyPart
        ColumnLayout {
            id: bodyColumn
            spacing: 8
            readonly property string type: editor.bodyType
            readonly property bool text: ["json", "xml", "text", "html"].includes(type)
            function formatText() { if (text) code.item.format(); }
            function findText() { if (text) code.item.find(); }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Picker {
                    ui: editor.ui
                    name: "Body type"
                    implicitWidth: 170
                    current: bodyColumn.type
                    options: [{id: "none", label: "No body"}, {id: "json", label: "JSON", line: true}, {id: "xml", label: "XML"}, {id: "html", label: "HTML"}, {id: "text", label: "Plain text"},
                        {id: "form", label: "URL encoded", line: true}, {id: "multipart", label: "Multipart form"}, {id: "binary", label: "File"}]
                    onPicked: id => {
                        editor.item.body.type = id;
                        editor.redraw();
                        editor.edited();
                    }
                }
                Item { Layout.fillWidth: true }
                IconButton {
                    visible: bodyColumn.text && bodyColumn.type !== "text"
                    ink: editor.ui.ink
                    glyph: "logs"
                    label: "Format"
                    onClicked: bodyColumn.formatText()
                }
                IconButton {
                    visible: bodyColumn.text
                    ink: editor.ui.ink
                    glyph: "search"
                    tip: "Find (Ctrl+F)"
                    onClicked: bodyColumn.findText()
                }
            }
            Loader {
                id: code
                visible: active
                active: bodyColumn.text
                Layout.fillWidth: true
                Layout.fillHeight: true
                sourceComponent: CodeEditor {
                    ui: editor.ui
                    names: editor.names
                    name: "Request body"
                    language: bodyColumn.type
                    validate: true
                    Component.onCompleted: load(editor.item.body.text)
                    onEdited: text => {
                        editor.item.body.text = text;
                        editor.edited();
                    }
                }
            }
            Loader {
                active: ["form", "multipart"].includes(bodyColumn.type)
                visible: active
                Layout.fillWidth: true
                Layout.fillHeight: true
                sourceComponent: Rows {
                    ui: editor.ui
                    service: editor.service
                    names: editor.names
                    files: bodyColumn.type === "multipart"
                    nameHint: "Field"
                    rows: editor.item.body.fields
                    onEdited: editor.edited()
                }
            }
            FileField {
                visible: bodyColumn.type === "binary"
                Layout.fillWidth: true
                ui: editor.ui
                service: editor.service
                names: editor.names
                value: editor.item.body.file ?? ""
                onEdited: value => {
                    editor.item.body.file = value;
                    editor.edited();
                }
            }
            Text {
                visible: bodyColumn.type === "none" || bodyColumn.type === "binary"
                Layout.fillWidth: true
                Layout.fillHeight: true
                text: bodyColumn.type === "none" ? "This request has no body." : "The file is read from disk while it is sent."
                color: editor.ui.faint
                font.pixelSize: 12
            }
        }
    }
    Component {
        id: graphPart
        ColumnLayout {
            spacing: 8
            function formatText() { variables.format(); }
            function findText() { query.find(); }
            CodeEditor {
                id: query
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: 200
                ui: editor.ui
                names: editor.names
                name: "GraphQL query"
                language: "graphql"
                placeholder: "query { … }"
                Component.onCompleted: load(editor.item.body.text)
                onEdited: text => {
                    editor.item.body.text = text;
                    editor.edited();
                }
            }
            SectionLabel { ink: editor.ui.ink; title: "Variables" }
            CodeEditor {
                id: variables
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: 90
                ui: editor.ui
                names: editor.names
                name: "GraphQL variables"
                language: "json"
                validate: true
                placeholder: "{ }"
                Component.onCompleted: load(editor.item.body.variables)
                onEdited: text => {
                    editor.item.body.variables = text;
                    editor.edited();
                }
            }
        }
    }
    Component {
        id: authPart
        AuthEditor {
            ui: editor.ui
            service: editor.service
            names: editor.names
            level: editor.item
            inheritedFrom: {
                editor.service.rev;
                const doc = editor.service.doc;
                const levels = [[doc, "the workspace"], [editor.service.environment, "the environment " + editor.service.environment?.name], ...Model.chain(doc, editor.item).map(node => [node, node.name])];
                return levels.reverse().find(([level]) => level?.auth?.type && !["inherit", "none"].includes(level.auth.type))?.[1] ?? "";
            }
            onEdited: editor.edited()
        }
    }
    Component {
        id: checksPart
        ChecksEditor {
            ui: editor.ui
            service: editor.service
            names: editor.names
            item: editor.item
            onEdited: editor.edited()
            onResized: editor.redraw()
        }
    }
    Component {
        id: settingsPart
        SettingsEditor {
            ui: editor.ui
            service: editor.service
            names: editor.names
            level: editor.item
            onEdited: editor.edited()
        }
    }
    Component {
        id: scriptsPart
        ColumnLayout {
            id: scripts
            property string phase: "pre"
            property bool on: !!editor.item.scripts
            spacing: 8
            function findText() { code.find(); }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                SegmentedTabs {
                    ink: editor.ui.ink
                    tone: editor.ui.tone
                    current: scripts.phase
                    model: [{id: "pre", label: "Before sending"}, {id: "post", label: "After the response"}]
                    onPicked: id => {
                        scripts.phase = id;
                        code.load(editor.item[id]);
                    }
                }
                Item { Layout.fillWidth: true }
                Text { text: "Run scripts"; color: editor.ui.muted; font.pixelSize: 12 }
                Toggle {
                    ui: editor.ui
                    name: "Run scripts"
                    checked: scripts.on
                    onToggled: {
                        scripts.on = editor.item.scripts = checked;
                        editor.edited();
                    }
                }
            }
            CodeEditor {
                id: code
                Layout.fillWidth: true
                Layout.fillHeight: true
                ui: editor.ui
                name: "Script"
                language: "script"
                placeholder: scripts.phase === "pre" ? 'pm.variables.set("requestId", String(Date.now()));' : 'pm.test("is OK", () => pm.response.to.have.status(200));'
                Component.onCompleted: load(editor.item[scripts.phase])
                onEdited: text => {
                    // The first script written here turns scripts on; imported ones wait for the switch.
                    if (text && !editor.item.pre && !editor.item.post)
                        scripts.on = editor.item.scripts = true;
                    editor.item[scripts.phase] = text;
                    editor.edited();
                }
            }
            Text {
                Layout.fillWidth: true
                text: editor.service.tools.scripts ? "JavaScript with the pm API, in a sandbox without network or files, for up to 5 seconds."
                    : "Scripts need the quickjs-ng and bubblewrap packages, which are not installed."
                wrapMode: Text.WordWrap
                color: editor.service.tools.scripts ? editor.ui.faint : editor.ui.warn
                font.pixelSize: 11
            }
        }
    }
    Component.onCompleted: section = kind === "graphql" ? "body" : !["GET", "HEAD", "OPTIONS"].includes(item?.method) && item?.body.type !== "none" && kind === "http" ? "body" : "params"
}
