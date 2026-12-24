import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// What a workspace, environment or folder hands down to its requests.
ColumnLayout {
    id: editor
    required property var ui
    required property var service
    required property string tab // "workspace", "env:<id>" or "folder:<id>"
    property string section: "general"
    readonly property string kind: tab.split(":")[0]
    readonly property var level: kind === "workspace" ? service.doc : kind === "env" ? service.doc?.environments.find(row => row.id === tab.slice(4)) ?? null : Model.find(service.doc, tab.slice(7))
    readonly property var names: { service.rev; return Model.variables(service.doc, kind === "folder" ? {parent: level?.id} : null); }
    signal prompt(var question)
    spacing: 12

    SegmentedTabs {
        ink: editor.ui.ink
        tone: editor.ui.tone
        current: editor.section
        model: [{id: "general", label: "General"}, {id: "variables", label: "Variables"}, {id: "headers", label: "Headers"}, {id: "auth", label: "Auth"}, {id: "settings", label: "Settings"}]
        onPicked: id => editor.section = id
    }
    Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: !!editor.level
        sourceComponent: ({general: generalPart, variables: variablesPart, headers: headersPart, auth: authPart, settings: settingsPart})[editor.section]
    }
    Component {
        id: generalPart
        ScrollView {
            id: general
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: general.availableWidth
                spacing: 12
                Labeled {
                    ui: editor.ui
                    label: "Name"
                    Field {
                        Layout.fillWidth: true
                        ui: editor.ui
                        name: "Name"
                        text: editor.level.name
                        onTextEdited: {
                            editor.level.name = text.trim() || "Untitled";
                            editor.kind === "workspace" ? editor.service.syncSpace() : editor.service.changed();
                        }
                    }
                }
                Labeled {
                    ui: editor.ui
                    label: "Base URL"
                    hint: editor.kind === "workspace" ? "Requests can then use a path alone, such as /users." : "Replaces the base URL set above it. Leave empty to inherit."
                    Field {
                        Layout.fillWidth: true
                        ui: editor.ui
                        names: editor.names
                        name: "Base URL"
                        code: !!text
                        placeholderText: "http://localhost:3000"
                        text: editor.level.baseUrl ?? ""
                        onTextEdited: {
                            editor.level.baseUrl = text.trim();
                            editor.service.changed();
                        }
                    }
                }
                Labeled {
                    visible: editor.kind !== "folder"
                    ui: editor.ui
                    label: "Color"
                    Repeater {
                        model: Model.COLORS
                        AbstractButton {
                            id: swatch
                            required property string modelData
                            readonly property bool on: { editor.service.rev; return editor.level?.color === modelData; }
                            implicitWidth: 28
                            implicitHeight: 28
                            Accessible.name: "Color " + modelData
                            onClicked: {
                                editor.level.color = modelData;
                                editor.kind === "workspace" ? editor.service.syncSpace() : editor.service.changed();
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            contentItem: Item {
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 18
                                    height: 18
                                    radius: 9
                                    color: swatch.modelData
                                }
                                Rectangle {
                                    visible: swatch.on || swatch.visualFocus
                                    anchors.fill: parent
                                    radius: 14
                                    color: "transparent"
                                    border.width: 2
                                    border.color: swatch.visualFocus ? editor.ui.ink : swatch.modelData
                                }
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                }
                Labeled {
                    visible: editor.kind === "workspace"
                    ui: editor.ui
                    label: "Icon"
                    Repeater {
                        model: Model.ICONS
                        IconButton {
                            required property string modelData
                            ink: editor.ui.ink
                            tone: editor.ui.tone
                            primary: { editor.service.rev; return editor.level?.icon === modelData; }
                            glyph: modelData
                            tip: modelData
                            onClicked: {
                                editor.level.icon = modelData;
                                editor.service.syncSpace();
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                }
                Labeled {
                    visible: editor.kind === "env"
                    ui: editor.ui
                    label: "Protect"
                    hint: "Asks before sending POST, PUT, PATCH, DELETE, CONNECT or GraphQL mutations while this environment is active."
                    Toggle {
                        ui: editor.ui
                        name: "Ask before requests that change data"
                        checked: !!editor.level.guard
                        onToggled: {
                            editor.level.guard = checked;
                            editor.service.changed();
                        }
                    }
                    Item { Layout.fillWidth: true }
                }
                Labeled {
                    visible: editor.kind === "workspace"
                    ui: editor.ui
                    label: "History limit"
                    hint: "Applies to every workspace. 0 turns the history off. The file also stays under " + editor.service.prefs.historyMb + " MB."
                    Field {
                        Layout.preferredWidth: 90
                        ui: editor.ui
                        name: "History limit"
                        validator: IntValidator { bottom: 0; top: 5000 }
                        text: editor.service.prefs.historyLimit
                        onEditingFinished: if (acceptableInput) editor.service.setPref("historyLimit", Number(text))
                    }
                    Text { text: "requests per workspace"; color: editor.ui.muted; font.pixelSize: 12 }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.topMargin: 6
                    spacing: 6
                    IconButton {
                        visible: editor.kind === "workspace"
                        ink: editor.ui.ink
                        glyph: "copy"
                        label: "Duplicate workspace"
                        onClicked: editor.service.duplicateWorkspace()
                    }
                    IconButton {
                        ink: editor.ui.ink
                        glyph: "upload"
                        label: "Export…"
                        onClicked: editor.prompt({kind: "export", what: editor.kind === "folder" ? editor.level.id : editor.tab})
                    }
                    IconButton {
                        ink: editor.ui.ink
                        danger: true
                        glyph: "trash"
                        label: "Delete…"
                        onClicked: editor.prompt({kind: "delete", what: editor.tab})
                    }
                }
            }
        }
    }
    Component {
        id: variablesPart
        ColumnLayout {
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: "Use a variable anywhere as {{name}}. Values set closer to the request win."
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: editor.ui.muted
                font.pixelSize: 12
            }
            Rows {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ui: editor.ui
                service: editor.service
                names: editor.names
                secrets: true
                rows: editor.level.variables
                onEdited: editor.service.touch()
            }
        }
    }
    Component {
        id: headersPart
        Rows {
            ui: editor.ui
            service: editor.service
            names: editor.names
            rows: editor.level.headers
            onEdited: editor.service.touch()
        }
    }
    Component {
        id: authPart
        AuthEditor {
            ui: editor.ui
            service: editor.service
            names: editor.names
            level: editor.level
            root: editor.kind === "workspace"
            inheritedFrom: editor.kind === "env" ? "the workspace" : "the level above"
            onEdited: editor.service.touch()
        }
    }
    Component {
        id: settingsPart
        SettingsEditor {
            ui: editor.ui
            service: editor.service
            names: editor.names
            level: editor.level
            onEdited: editor.service.touch()
        }
    }
}
