import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// The panel's content in either mode, with the dialogs and shortcuts both share.
ColumnLayout {
    id: view
    required property var ui
    required property var service
    readonly property bool expanded: service.prefs.expanded
    readonly property bool ready: service.loaded && !!service.doc
    spacing: 10

    function expand(tab) {
        service.setPref("expanded", true);
        if (tab)
            service.openTab(tab);
    }
    function focusUrl() { mode.item?.focusUrl(); }
    function folders(none) {
        const list = [];
        const children = parent => service.doc.items.filter(item => item.type === "folder" && item.parent === parent);
        const visit = (parent, depth) => { for (const node of children(parent)) { list.push({id: node.id, label: "   ".repeat(depth) + node.name, short: node.name, glyph: "folder"}); visit(node.id, depth + 1); } };
        visit("", 0);
        return [{id: "", label: none}].concat(list);
    }
    function save() {
        const item = service.current;
        if (!item)
            return;
        if (!item.draft) {
            service.flush();
            service.say("Saved. Changes also save on their own.");
            return;
        }
        prompt.ask({title: "Save request", value: item.name || Model.label(item).split("?")[0].slice(0, 80), options: folders("Top level"), option: item.parent, confirm: "Save",
            done: (name, folder) => service.saveRequest(item.id, name, folder)});
    }
    function handle(question) {
        const doc = service.doc;
        switch (question.kind) {
        case "open": expand(question.tab); break;
        case "workspace": prompt.ask({title: "New workspace", note: "It starts with the environments Local, Development, Homologation and Production.", value: "", confirm: "Create", done: name => { service.addWorkspace(name); expand(""); }}); break;
        case "environment": prompt.ask({title: "New environment", value: "", confirm: "Create", done: name => { service.addEnvironment(name); expand(""); }}); break;
        case "folder": prompt.ask({title: question.parent ? "New folder" : "New collection", value: "", confirm: "Create", done: name => service.addFolder(name, question.parent ?? "")}); break;
        case "rename": prompt.ask({title: "Rename", value: Model.label(Model.find(doc, question.id)), done: name => service.rename(question.id, name)}); break;
        case "clear": prompt.ask({title: "Clear the history of " + doc.name + "?", note: "Stored responses go with it. Saved requests stay.", danger: true, confirm: "Clear", done: () => service.historyJob({op: "clear"})}); break;
        case "close": {
            const item = Model.find(doc, question.tab);
            if (item?.draft && (item.body.text || item.headers.length || item.params.length || item.url) && !service.run(question.tab)?.response)
                prompt.ask({title: "Close without saving?", note: "This request was never sent, so it is not in the history either.", danger: true, confirm: "Close", done: () => service.closeTab(question.tab)});
            else
                service.closeTab(question.tab);
            break;
        }
        case "import":
            prompt.ask({title: "Import", note: "Paste a cURL command, a Postman, Insomnia or OpenAPI 3 document, or the address of one.", long: "", hint: "curl https://…   or   http://localhost:3000/openapi.json",
                options: folders("Top level"), option: question.into ?? "", optionLabel: "Collections go in", confirm: "Import",
                done: (text, into) => service.importFrom({text}, into), extra: {label: "Choose a file…", glyph: "folder", done: into => service.importFrom({pick: true}, into)}});
            break;
        case "export": {
            const what = question.what;
            prompt.ask({title: "Export", note: "Tokens, passwords and secret variables are left out.", options: [{id: "orla", label: "Orla (everything)"}].concat(what === "workspace" || what.startsWith("env:") ? [] : [{id: "postman", label: "Postman 2.1"}]), option: "orla",
                optionLabel: "Format", toggle: "Include credentials in readable form", confirm: "Export…", done: (_, format, credentials) => service.exportTo(what, format, credentials)});
            break;
        }
        case "delete": {
            const [kind, id] = question.what === "workspace" ? ["workspace", ""] : question.what.split(":");
            const node = kind === "env" ? doc.environments.find(row => row.id === id) : kind === "workspace" ? doc : Model.find(doc, id);
            const count = node.type === "folder" ? Model.sequence(doc, id).length : 0;
            prompt.ask({title: "Delete " + (kind === "workspace" ? node.name : Model.label(node)) + "?", danger: true, confirm: "Delete",
                note: kind === "workspace" ? "Its requests, environments, history, cookies and saved credentials are removed. This cannot be undone." : count ? count + (count === 1 ? " request goes" : " requests go") + " with it. This cannot be undone." : "This cannot be undone.",
                done: () => kind === "workspace" ? service.removeWorkspace() : kind === "env" ? service.removeEnvironment(id) : service.remove(id)});
            break;
        }
        }
    }
    Connections {
        target: view.service
        function onQuestionChanged() {
            const asked = view.service.question;
            if (!asked)
                return;
            prompt.ask({title: asked.kind === "run" ? "Run against " + asked.environment + "?" : "Send this " + asked.method + " to " + asked.environment + "?",
                note: asked.kind === "run" ? asked.count + (asked.count === 1 ? " request in this run changes" : " requests in this run change") + " data." : "This environment is protected, and the request can change data.",
                danger: true, confirm: asked.kind === "run" ? "Run" : "Send", done: () => view.service.answer(true)});
        }
    }

    Loader {
        id: mode
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: view.ready
        sourceComponent: view.expanded ? workbench : compact
    }
    Component {
        id: workbench
        Workbench { ui: view.ui; service: view.service; onPrompt: question => view.handle(question) }
    }
    Component {
        id: compact
        Compact { ui: view.ui; service: view.service; onPrompt: question => view.handle(question) }
    }
    Text {
        visible: !view.ready
        Layout.fillWidth: true
        Layout.fillHeight: true
        text: view.service.error || "Loading…"
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: view.service.error ? view.ui.bad : view.ui.muted
        font.pixelSize: 13
    }
    RowLayout {
        visible: view.ready && !view.service.engineReady
        Layout.fillWidth: true
        spacing: 8
        Text {
            Layout.fillWidth: true
            text: view.service.engineError || "Building the engine. This happens on first use and after updates; requests wait for it."
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: view.service.engineError ? view.ui.bad : view.ui.muted
            font.pixelSize: 12
        }
        IconButton {
            visible: !!view.service.engineError
            ink: view.ui.ink
            tone: view.ui.tone
            primary: true
            glyph: "restart"
            label: "Try again"
            onClicked: view.service.prepareEngine()
        }
    }
    Text {
        visible: !!text
        Layout.fillWidth: true
        text: view.service.notice
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 2
        wrapMode: Text.WordWrap
        color: view.service.noticeIsError ? view.ui.bad : view.ui.muted
        font.pixelSize: 12
    }
    Prompt {
        id: prompt
        ui: view.ui
        onClosed: if (view.service.question) view.service.question = null
    }

    component Key: Shortcut { enabled: view.ready && view.visible && !prompt.opened }
    Key { sequences: ["Ctrl+Return", "Ctrl+Enter"]; onActivated: view.service.send() }
    Key { sequence: "Ctrl+L"; onActivated: view.focusUrl() }
    Key { sequences: ["Ctrl+T", "Ctrl+N"]; onActivated: { view.service.newRequest(); Qt.callLater(view.focusUrl); } }
    Key { sequence: "Ctrl+W"; onActivated: view.handle({kind: "close", tab: view.service.tab}) }
    Key { sequence: "Ctrl+Tab"; onActivated: view.service.stepTab(1) }
    Key { sequences: ["Ctrl+Shift+Tab", "Ctrl+Shift+Backtab"]; onActivated: view.service.stepTab(-1) }
    Key { sequence: "Ctrl+S"; onActivated: view.save() }
    Key { sequence: "Ctrl+I"; onActivated: view.handle({kind: "import"}) }
    Key { sequence: "Ctrl+E"; onActivated: { view.service.cycleEnvironment(); view.service.say("Environment: " + (view.service.environment?.name ?? "none")); } }
    Key { sequence: "Ctrl+Shift+E"; onActivated: view.service.setPref("expanded", !view.expanded) }
    Key { sequence: "Ctrl+F"; onActivated: mode.item?.find() }
    Key { sequence: "Ctrl+Shift+F"; onActivated: mode.item?.format?.() }
    Key { sequence: "Ctrl+K"; onActivated: { if (!view.expanded) view.expand(""); Qt.callLater(() => mode.item?.focusSearch?.()); } }
    Key { sequence: "Ctrl+."; onActivated: view.service.stop() }
    Key { sequence: "F6"; onActivated: mode.item?.nextArea?.(1) }
    Key { sequence: "Shift+F6"; onActivated: mode.item?.nextArea?.(-1) }
    Repeater {
        model: 7
        Item {
            id: numbered
            required property int index
            visible: false
            Key { sequence: "Alt+" + (numbered.index + 1); onActivated: mode.item?.section?.(numbered.index) }
        }
    }
}
