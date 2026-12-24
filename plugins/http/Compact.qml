import QtQuick
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// Quick requests from the dock: the open request with its URL, and the result right below.
ColumnLayout {
    id: quick
    required property var ui
    required property var service
    signal prompt(var question)
    // The last request tab; settings tabs only make sense in the expanded mode.
    readonly property var item: { service.rev; const doc = service.doc; return Model.find(doc, doc.tab)?.type === "request" ? Model.find(doc, doc.tab) : doc.items.find(item => item.type === "request" && doc.tabs.includes(item.id)) ?? null; }
    readonly property var run: item ? service.run(item.id) : null
    spacing: 10
    function focusUrl() { url.focusUrl(); }
    function find() { result.item?.find?.(); }
    RowLayout {
        Layout.fillWidth: true
        SpacePickers { ui: quick.ui; service: quick.service; onPrompt: question => quick.prompt(question) }
        Item { Layout.fillWidth: true }
        IconButton { ink: quick.ui.ink; glyph: "terminal"; tip: "Import a cURL command (Ctrl+I)"; onClicked: quick.prompt({kind: "import"}) }
        IconButton { ink: quick.ui.ink; glyph: "plus"; tip: "New request (Ctrl+T)"; onClicked: { quick.service.newRequest(); url.focusUrl(); } }
    }
    UrlBar {
        id: url
        Layout.fillWidth: true
        ui: quick.ui
        service: quick.service
        item: quick.item
        names: { quick.service.rev; return Model.variables(quick.service.doc, quick.item); }
    }
    Loader {
        id: result
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: !!quick.run && !!quick.item
        visible: active
        sourceComponent: ResponsePane {
            ui: quick.ui
            service: quick.service
            requestId: quick.item?.id ?? ""
            compact: true
        }
    }
    Text {
        visible: !result.active
        Layout.fillWidth: true
        text: "Enter sends the request. Press Ctrl+Shift+E for headers, body, collections and history."
        wrapMode: Text.WordWrap
        color: quick.ui.faint
        font.pixelSize: 12
    }
    Item { visible: !result.active; Layout.fillHeight: true }
}
