import QtQuick
import QtQuick.Layouts
import "../../components"

// The active workspace and environment.
RowLayout {
    id: pickers
    required property var ui
    required property var service
    signal prompt(var question)
    spacing: 6
    Picker {
        ui: pickers.ui
        name: "Workspace"
        bold: true
        menuWidth: 270
        Layout.maximumWidth: 220
        current: { pickers.service.rev; return pickers.service.index.active; }
        options: { pickers.service.rev; return pickers.service.spaces.map(row => ({id: row.id, label: row.name, color: row.color, glyph: row.icon})).concat([{id: "+settings", label: "Workspace settings", glyph: "sliders", line: true}, {id: "+new", label: "New workspace…", glyph: "plus"}]); }
        onPicked: id => id === "+new" ? pickers.prompt({kind: "workspace"}) : id === "+settings" ? pickers.prompt({kind: "open", tab: "workspace"}) : pickers.service.switchTo(id)
    }
    Picker {
        ui: pickers.ui
        name: "Environment"
        menuWidth: 250
        Layout.maximumWidth: 170
        placeholder: "No environment"
        current: { pickers.service.rev; return pickers.service.doc?.environment || "+none"; }
        options: {
            pickers.service.rev;
            const doc = pickers.service.doc;
            const list = (doc?.environments ?? []).map(row => ({id: row.id, label: row.name, color: row.color || String(pickers.ui.muted), detail: row.guard ? "protected" : ""}));
            return list.concat([{id: "+none", label: "No environment", line: true}].concat(doc?.environment ? [{id: "+settings", label: "Edit this environment", glyph: "sliders", line: true}] : [], [{id: "+new", label: "New environment…", glyph: "plus"}]));
        }
        onPicked: id => id === "+new" ? pickers.prompt({kind: "environment"}) : id === "+settings" ? pickers.prompt({kind: "open", tab: "env:" + pickers.service.doc.environment}) : pickers.service.setEnvironment(id === "+none" ? "" : id)
    }
}
