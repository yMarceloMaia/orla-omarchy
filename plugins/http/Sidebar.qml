import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// Collections, history and cookies of the workspace.
ColumnLayout {
    id: bar
    required property var ui
    required property var service
    property string view: "tree"
    property string query: ""
    property bool favorites: false
    readonly property var rows: { service.rev; return view === "tree" ? Model.tree(service.doc, query, favorites) : []; }
    readonly property var past: {
        const words = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
        return service.history.filter(row => words.every(word => [row.method, row.url, row.name, row.status, row.environment].join(" ").toLowerCase().includes(word)));
    }
    signal prompt(var question)
    spacing: 8
    function focusSearch() {
        search.forceActiveFocus();
        search.selectAll();
    }
    function show(next) {
        view = next;
        service.historyShown = next === "history";
        if (next === "history" && !service.historyLoaded)
            service.loadHistory();
        if (next === "cookies")
            service.cookieJob({op: "list"});
    }
    Component.onDestruction: service.historyShown = false
    // The document changed: what is on screen belongs to another workspace.
    Connections {
        target: bar.service
        function onDocChanged() { if (bar.service.doc) bar.show(bar.view); }
    }

    SegmentedTabs {
        ink: bar.ui.ink
        tone: bar.ui.tone
        current: bar.view
        model: [{id: "tree", label: "Requests"}, {id: "history", label: "History"}, {id: "cookies", label: "Cookies"}]
        onPicked: id => bar.show(id)
    }
    RowLayout {
        visible: bar.view !== "cookies"
        Layout.fillWidth: true
        spacing: 2
        Field {
            id: search
            Layout.fillWidth: true
            leftPadding: 28
            ui: bar.ui
            placeholderText: bar.view === "tree" ? "Search" : "Search history"
            onTextChanged: bar.query = text
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && !!text
            Keys.onEscapePressed: text = ""
            Keys.onDownPressed: (bar.view === "tree" ? tree : past).forceActiveFocus()
            onAccepted: if (bar.view === "tree" && bar.rows.length) tree.activate(0)
            LineIcon { x: 9; anchors.verticalCenter: parent.verticalCenter; width: 13; height: 13; name: "search"; color: bar.ui.faint }
        }
        IconButton { visible: bar.view === "tree"; ink: bar.ui.ink; tone: bar.ui.tone; primary: bar.favorites; glyph: bar.favorites ? "pinned" : "pin"; tip: "Favorites only"; onClicked: bar.favorites = !bar.favorites }
        IconButton {
            id: adder
            visible: bar.view === "tree"
            ink: bar.ui.ink
            glyph: "plus"
            tip: "Add"
            onClicked: addMenu.open()
            Choices {
                id: addMenu
                ui: bar.ui
                y: adder.height + 4
                x: adder.width - width
                options: [{id: "request", label: "New request", glyph: "plus", detail: "Ctrl+T"}, {id: "folder", label: "New collection…", glyph: "folder"}, {id: "import", label: "Import…", glyph: "download", detail: "Ctrl+I", line: true},
                    {id: "run", label: "Run everything", glyph: "play", line: true}]
                onPicked: id => id === "request" ? bar.service.newRequest() : id === "run" ? bar.service.openTab("run:all") : bar.prompt({kind: id})
            }
        }
        IconButton { visible: bar.view === "history"; ink: bar.ui.ink; danger: true; glyph: "trash"; tip: "Clear history…"; enabled: bar.service.history.length > 0; onClicked: bar.prompt({kind: "clear"}) }
    }

    // Requests
    ListView {
        id: tree
        visible: bar.view === "tree"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: bar.rows
        activeFocusOnTab: true
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        ScrollBar.vertical: ScrollBar {}
        Accessible.role: Accessible.Tree
        Accessible.name: "Requests"
        property string held: "" // the row the keyboard is on, kept across redraws
        property string dragged: ""
        property int dropIndex: -1
        property string dropPlace: ""
        onModelChanged: {
            const at = bar.rows.findIndex(row => row.id === held);
            currentIndex = at;
        }
        function hold(index) {
            currentIndex = index;
            held = bar.rows[index]?.id ?? "";
        }
        function activate(index) {
            const row = bar.rows[index];
            if (!row)
                return;
            hold(index);
            row.type === "folder" ? bar.service.toggleFolder(row.id) : bar.service.openTab(row.id);
        }
        Keys.onPressed: event => {
            const row = bar.rows[currentIndex];
            event.accepted = true;
            if (event.key === Qt.Key_Down)
                hold(Math.min(count - 1, currentIndex + 1));
            else if (event.key === Qt.Key_Up)
                currentIndex <= 0 ? search.forceActiveFocus() : hold(currentIndex - 1);
            else if (!row)
                event.accepted = false;
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                activate(currentIndex);
            else if (event.key === Qt.Key_Right && row.type === "folder" && !row.open || event.key === Qt.Key_Left && row.type === "folder" && row.open)
                bar.service.toggleFolder(row.id);
            else if (event.key === Qt.Key_F2)
                bar.prompt({kind: "rename", id: row.id});
            else if (event.key === Qt.Key_Delete)
                bar.prompt({kind: "delete", what: "item:" + row.id});
            else if (event.key === Qt.Key_Menu)
                nodeMenu.show(row, currentItem);
            else
                event.accepted = false;
        }
        delegate: Item {
            id: node
            required property var modelData
            required property int index
            width: ListView.view.width
            height: 30
            opacity: tree.dragged === modelData.id ? 0.4 : 1
            Accessible.role: Accessible.TreeItem
            Accessible.name: (modelData.type === "folder" ? "Folder " : modelData.badge + " ") + modelData.name
            Rectangle {
                anchors.fill: parent
                anchors.rightMargin: 6
                radius: 7
                color: tree.dropIndex === node.index && tree.dropPlace === "inside" ? Qt.alpha(bar.ui.tone, 0.24)
                    : bar.service.tab === node.modelData.id ? Qt.alpha(bar.ui.tone, 0.17) : over.hovered ? Qt.alpha(bar.ui.ink, 0.06) : "transparent"
                border.width: node.ListView.isCurrentItem && tree.activeFocus ? 1.5 : 0
                border.color: bar.ui.tone
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 6 + node.modelData.depth * 13
                    anchors.rightMargin: 4
                    spacing: 6
                    LineIcon {
                        visible: node.modelData.type === "folder"
                        width: 11
                        height: 11
                        name: node.modelData.open ? "chevron-down" : "chevron"
                        color: bar.ui.muted
                    }
                    Text {
                        visible: node.modelData.type === "request"
                        Layout.preferredWidth: 34
                        text: node.modelData.badge
                        color: bar.ui.method(node.modelData.method, node.modelData.kind)
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                    Text {
                        Layout.fillWidth: true
                        text: node.modelData.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: bar.ui.ink
                        font.pixelSize: 13
                        font.weight: node.modelData.type === "folder" ? Font.DemiBold : Font.Normal
                    }
                    LineIcon { visible: node.modelData.favorite && !over.hovered; width: 12; height: 12; name: "pinned"; color: bar.ui.warn }
                    IconButton {
                        visible: over.hovered
                        implicitWidth: 24
                        implicitHeight: 24
                        focusPolicy: Qt.NoFocus
                        ink: bar.ui.ink
                        glyph: "more"
                        tip: "Actions"
                        onClicked: nodeMenu.show(node.modelData, node)
                    }
                }
            }
            Rectangle {
                visible: tree.dropIndex === node.index && ["before", "after"].includes(tree.dropPlace)
                y: tree.dropPlace === "before" ? -1 : parent.height - 1
                x: 6 + node.modelData.depth * 13
                width: parent.width - x - 8
                height: 2
                radius: 1
                color: bar.ui.tone
            }
            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { tree.forceActiveFocus(); tree.activate(node.index); } }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: nodeMenu.show(node.modelData, node) }
            DragHandler {
                target: null
                // Order only means something in the full tree.
                enabled: !bar.query && !bar.favorites
                onActiveChanged: {
                    if (active) {
                        tree.dragged = node.modelData.id;
                        return;
                    }
                    const target = bar.rows[tree.dropIndex], id = tree.dragged, place = tree.dropPlace;
                    tree.dragged = "";
                    tree.dropIndex = -1;
                    if (target && id)
                        Qt.callLater(bar.service.move, id, target.id, place);
                }
                onCentroidChanged: {
                    if (!active)
                        return;
                    const y = node.mapToItem(tree.contentItem, 0, centroid.position.y).y;
                    const index = Math.max(0, Math.min(tree.count - 1, Math.floor(y / 30)));
                    const part = y / 30 - index;
                    const folder = bar.rows[index]?.type === "folder";
                    tree.dropIndex = bar.rows[index]?.id === tree.dragged ? -1 : index;
                    tree.dropPlace = folder && part > 0.25 && part < 0.75 ? "inside" : part < 0.5 ? "before" : folder && bar.rows[index].open ? "inside" : "after";
                }
            }
        }
        Column {
            anchors.centerIn: parent
            width: parent.width - 20
            visible: !tree.count
            spacing: 8
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: bar.query ? "Nothing matches" : bar.favorites ? "No favorites yet" : "Save a request with Ctrl+S, or import a collection"
                color: bar.ui.muted
                font.pixelSize: 13
            }
            IconButton { visible: !bar.query && !bar.favorites; anchors.horizontalCenter: parent.horizontalCenter; ink: bar.ui.ink; tone: bar.ui.tone; primary: true; glyph: "download"; label: "Import…"; onClicked: bar.prompt({kind: "import"}) }
        }
        Choices {
            id: nodeMenu
            property var node: null
            ui: bar.ui
            function show(row, item) {
                node = row;
                const at = item.mapToItem(tree, 0, item.height);
                x = 20;
                y = Math.min(at.y, Math.max(0, tree.height - 260));
                open();
            }
            options: !node ? [] : node.type === "folder" ? [
                {id: "add", label: "New request here", glyph: "plus"}, {id: "folder", label: "New folder…", glyph: "folder"}, {id: "run", label: "Run in order", glyph: "play"},
                {id: "settings", label: "Variables, auth and headers", glyph: "sliders"}, {id: "rename", label: "Rename…", glyph: "edit", detail: "F2", line: true}, {id: "duplicate", label: "Duplicate", glyph: "copy"}, {id: "importHere", label: "Import here…", glyph: "download"},
                {id: "export", label: "Export…", glyph: "upload"}, {id: "delete", label: "Delete…", glyph: "trash", danger: true, line: true}
            ] : [
                {id: "send", label: "Open and send", glyph: "play"}, {id: "favorite", label: node.favorite ? "Remove from favorites" : "Add to favorites", glyph: "pin"}, {id: "rename", label: "Rename…", glyph: "edit", detail: "F2"},
                {id: "duplicate", label: "Duplicate", glyph: "copy"}, {id: "curl", label: "Copy as cURL", glyph: "terminal", line: true}, {id: "curlFull", label: "Copy as cURL with credentials", glyph: "terminal"}, {id: "export", label: "Export…", glyph: "upload"},
                {id: "delete", label: "Delete…", glyph: "trash", danger: true, line: true}
            ]
            onPicked: id => {
                const key = node.id;
                switch (id) {
                case "add": bar.service.addRequestTo(key); break;
                case "folder": bar.prompt({kind: "folder", parent: key}); break;
                case "run": bar.service.openTab("run:" + key); break;
                case "settings": bar.service.openTab("folder:" + key); break;
                case "send": bar.service.openTab(key); bar.service.send(key); break;
                case "favorite": bar.service.toggleFavorite(key); break;
                case "duplicate": bar.service.duplicate(key); break;
                case "curl": bar.service.copyCurl(key, false); break;
                case "curlFull": bar.service.copyCurl(key, true); break;
                case "importHere": bar.prompt({kind: "import", into: key}); break;
                case "rename": bar.prompt({kind: "rename", id: key}); break;
                case "export": bar.prompt({kind: "export", what: key}); break;
                case "delete": bar.prompt({kind: "delete", what: "item:" + key}); break;
                }
            }
        }
    }

    // History
    ListView {
        id: past
        visible: bar.view === "history"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 1
        model: visible ? bar.past : []
        activeFocusOnTab: true
        keyNavigationEnabled: true
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        ScrollBar.vertical: ScrollBar {}
        Accessible.name: "History"
        Keys.onReturnPressed: event => bar.service.fromHistory(bar.past[currentIndex].id, !!(event.modifiers & Qt.ControlModifier))
        Keys.onDeletePressed: bar.service.historyJob({op: "delete", ids: [bar.past[currentIndex].id]})
        delegate: Rectangle {
            id: entry
            required property var modelData
            required property int index
            width: ListView.view.width - 6
            height: 44
            radius: 7
            color: over2.hovered ? Qt.alpha(bar.ui.ink, 0.06) : "transparent"
            border.width: ListView.isCurrentItem && past.activeFocus ? 1.5 : 0
            border.color: bar.ui.tone
            HoverHandler { id: over2; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { past.currentIndex = entry.index; bar.service.fromHistory(entry.modelData.id, false); } }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 6
                spacing: 1
                RowLayout {
                    spacing: 6
                    Text { text: entry.modelData.method; color: bar.ui.method(entry.modelData.method, entry.modelData.kind); font.pixelSize: 10; font.weight: Font.Bold }
                    Text { Layout.fillWidth: true; text: entry.modelData.url.replace(/^\w+:\/\/[^/]*/, "") || entry.modelData.url; textFormat: Text.PlainText; elide: Text.ElideMiddle; color: bar.ui.ink; font.pixelSize: 12 }
                }
                RowLayout {
                    spacing: 8
                    Text { text: entry.modelData.status || "Failed"; color: bar.ui.status(entry.modelData.status); font.pixelSize: 11; font.weight: Font.DemiBold }
                    Text { text: Model.duration(entry.modelData.ms); color: bar.ui.muted; font.pixelSize: 11 }
                    Text {
                        Layout.fillWidth: true
                        readonly property var when: new Date(entry.modelData.at)
                        text: Qt.formatDateTime(when, when.toDateString() === new Date().toDateString() ? "HH:mm:ss" : "dd/MM HH:mm") + (entry.modelData.environment ? " · " + entry.modelData.environment : "")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: bar.ui.faint
                        font.pixelSize: 11
                    }
                }
            }
            Rectangle {
                visible: over2.hovered
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.rightMargin: 4
                width: tools.implicitWidth + 4
                height: 30
                radius: 8
                color: bar.ui.background
                Row {
                    id: tools
                    anchors.centerIn: parent
                    IconButton { ink: bar.ui.ink; tone: bar.ui.tone; glyph: "play"; tip: "Send again"; onClicked: bar.service.fromHistory(entry.modelData.id, true) }
                    IconButton { ink: bar.ui.ink; danger: true; glyph: "trash"; tip: "Delete"; onClicked: bar.service.historyJob({op: "delete", ids: [entry.modelData.id]}) }
                }
            }
        }
        Text { anchors.centerIn: parent; visible: !past.count; text: bar.query ? "Nothing matches" : "No requests sent yet"; color: bar.ui.muted; font.pixelSize: 13 }
    }

    // Cookies
    ColumnLayout {
        visible: bar.view === "cookies"
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 6
        ListView {
            id: jar
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 1
            model: bar.service.cookies
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            section.property: "modelData.domain"
            section.delegate: Text { required property string section; text: section; textFormat: Text.PlainText; topPadding: 6; bottomPadding: 3; color: bar.ui.muted; font.pixelSize: 11; font.weight: Font.DemiBold }
            delegate: RowLayout {
                id: cookie
                required property var modelData
                property bool open: false
                width: ListView.view.width - 6
                spacing: 4
                Text { Layout.fillWidth: true; Layout.leftMargin: 4; text: cookie.modelData.name + " = " + (cookie.open ? cookie.modelData.value : "••••••"); textFormat: Text.PlainText; elide: Text.ElideRight; color: bar.ui.ink; font.family: bar.ui.mono; font.pixelSize: 12 }
                IconButton { ink: bar.ui.ink; glyph: cookie.open ? "eye-off" : "eye"; tip: cookie.open ? "Hide" : "Show"; onClicked: cookie.open = !cookie.open }
                IconButton { ink: bar.ui.ink; danger: true; glyph: "close"; tip: "Delete"; onClicked: bar.service.cookieJob({op: "remove", cookie: cookie.modelData}) }
            }
            Text { anchors.centerIn: parent; visible: !jar.count; text: "No cookies stored"; color: bar.ui.muted; font.pixelSize: 13 }
        }
        Field { id: domain; Layout.fillWidth: true; ui: bar.ui; placeholderText: "Domain, such as localhost" }
        RowLayout {
            spacing: 4
            Field { id: cookieName; Layout.fillWidth: true; Layout.preferredWidth: 80; ui: bar.ui; placeholderText: "Name" }
            Field { id: cookieValue; Layout.fillWidth: true; Layout.preferredWidth: 80; ui: bar.ui; placeholderText: "Value"; echoMode: TextInput.Password }
        }
        RowLayout {
            IconButton {
                ink: bar.ui.ink
                glyph: "plus"
                label: "Add"
                enabled: !!domain.text.trim() && !!cookieName.text.trim()
                onClicked: {
                    bar.service.cookieJob({op: "set", cookie: {domain: domain.text.trim(), name: cookieName.text.trim(), value: cookieValue.text, path: "/"}});
                    cookieName.text = cookieValue.text = "";
                }
            }
            Item { Layout.fillWidth: true }
            IconButton { ink: bar.ui.ink; danger: true; glyph: "trash"; label: "Clear all"; enabled: jar.count > 0; onClicked: bar.service.cookieJob({op: "clear"}) }
        }
    }
}
