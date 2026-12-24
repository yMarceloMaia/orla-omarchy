import QtQuick
import QtQuick.Controls.Basic
import "../../components"
import "Code.js" as Code

// Formatted text as rows: only what is on screen exists, so long bodies stay cheap. JSON folds and gives up its paths.
Item {
    id: view
    required property var ui
    property string text: ""
    property string language: "text"
    property string query: ""
    property var lines: []
    property var folded: ({})
    property var shown: []
    property var hits: []
    property int hit: -1
    property bool working: false
    readonly property bool json: language === "json"
    signal extract(string path, string name)
    signal copy(string text)
    onTextChanged: Qt.callLater(rebuild)
    onLanguageChanged: Qt.callLater(rebuild)
    onQueryChanged: searchTimer.restart()

    property var reader: null
    function rebuild() {
        builder.stop();
        folded = {};
        hits = [];
        hit = -1;
        if (json) {
            reader = Code.reader(text);
            working = true;
            builder.start();
            builder.triggered();
        } else {
            reader = null;
            working = false;
            const formatted = text.length < 400000 ? Code.format(text, language) : text;
            lines = formatted ? formatted.split("\n") : [];
            settle();
        }
    }
    // Read in slices, a few milliseconds each.
    Timer {
        id: builder
        interval: 1
        repeat: true
        onTriggered: {
            if (!view.reader || !Code.step(view.reader, 6000))
                return;
            stop();
            view.lines = view.reader.lines;
            view.reader = null;
            view.working = false;
            view.settle();
        }
    }
    function settle() {
        shown = json ? Code.visible(lines, folded) : lines.map((_, index) => index);
        list.positionViewAtBeginning();
        if (query)
            search();
    }
    function toggle(at) {
        const y = list.contentY;
        folded = Object.assign({}, folded, {[at]: !folded[at]});
        shown = Code.visible(lines, folded);
        list.contentY = Math.min(y, Math.max(0, list.contentHeight - list.height));
    }
    function foldAll(yes) {
        const next = {};
        if (yes)
            lines.forEach((line, at) => { if (line.open && line.depth > 0) next[at] = true; });
        folded = next;
        shown = Code.visible(lines, next);
        list.positionViewAtBeginning();
    }
    function plain(at) { return json ? Code.lineText(lines[at]) : lines[at]; }
    function search() {
        const wanted = query.toLowerCase(), found = [];
        if (wanted)
            for (let at = 0; at < lines.length && found.length < 5000; at++)
                if (plain(at).toLowerCase().includes(wanted))
                    found.push(at);
        hits = found;
        hit = found.length ? 0 : -1;
        reveal();
    }
    function next(by) {
        if (!hits.length)
            return;
        hit = (hit + by + hits.length) % hits.length;
        reveal();
    }
    function reveal() {
        if (hit < 0)
            return;
        const at = hits[hit];
        if (json && !shown.includes(at)) {
            const open = Object.assign({}, folded);
            for (let up = lines[at].parent; up >= 0; up = lines[up].parent)
                delete open[up];
            folded = open;
            shown = Code.visible(lines, open);
        }
        list.positionViewAtIndex(shown.indexOf(at), ListView.Center);
        list.currentIndex = shown.indexOf(at);
    }
    Timer {
        id: searchTimer
        interval: 160
        onTriggered: view.search()
    }
    FontMetrics {
        id: metrics
        font.family: view.ui.mono
        font.pixelSize: 13
    }
    readonly property real gutter: metrics.averageCharacterWidth * Math.max(2, String(lines.length).length) + 14
    ListView {
        id: list
        anchors.fill: parent
        clip: true
        model: view.shown.length
        reuseItems: true
        activeFocusOnTab: true
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        highlightMoveDuration: 0
        ScrollBar.vertical: ScrollBar {}
        Accessible.name: "Response body"
        Keys.onRightPressed: if (currentIndex >= 0 && view.folded[view.shown[currentIndex]]) view.toggle(view.shown[currentIndex])
        Keys.onLeftPressed: if (currentIndex >= 0 && view.lines[view.shown[currentIndex]]?.open && !view.folded[view.shown[currentIndex]]) view.toggle(view.shown[currentIndex])
        Keys.onPressed: event => {
            if (event.matches(StandardKey.Copy) && currentIndex >= 0) {
                view.copy(view.json ? Code.plainValue(view.lines, view.shown[currentIndex]) : view.lines[view.shown[currentIndex]]);
                event.accepted = true;
            }
        }
        delegate: Rectangle {
            id: row
            required property int index
            readonly property int at: view.shown[index] ?? 0
            readonly property var line: view.lines[at]
            readonly property bool foldable: view.json && !!line?.open && line.end > at
            readonly property bool closed: foldable && !!view.folded[at]
            width: ListView.view.width
            height: Math.max(20, body.implicitHeight + 3)
            color: view.hits.length && view.hits[view.hit] === at ? Qt.alpha(view.ui.warn, 0.26) : ListView.isCurrentItem && list.activeFocus ? Qt.alpha(view.ui.ink, 0.08)
                : view.query && view.plain(at)?.toLowerCase().includes(view.query.toLowerCase()) ? Qt.alpha(view.ui.warn, 0.1) : hover.hovered ? Qt.alpha(view.ui.ink, 0.035) : "transparent"
            HoverHandler { id: hover }
            TapHandler {
                onTapped: {
                    list.forceActiveFocus();
                    list.currentIndex = row.index;
                    if (row.foldable)
                        view.toggle(row.at);
                }
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: {
                    list.currentIndex = row.index;
                    menu.at = row.at;
                    menu.x = Math.min(point.position.x, list.width - menu.width);
                    menu.y = Math.min(row.y - list.contentY + point.position.y, list.height - 120);
                    menu.open();
                }
            }
            Text {
                width: view.gutter - 10
                y: 2
                horizontalAlignment: Text.AlignRight
                text: row.at + 1
                color: view.ui.faint
                font.family: view.ui.mono
                font.pixelSize: 11
            }
            LineIcon {
                visible: row.foldable
                x: body.x - 13
                y: 4
                width: 11
                height: 11
                name: row.closed ? "chevron" : "chevron-down"
                color: view.ui.muted
            }
            Text {
                id: body
                y: 1
                x: view.gutter + 12 + (view.json ? (row.line?.depth ?? 0) * metrics.averageCharacterWidth * 2 : 0)
                width: Math.max(60, parent.width - x - 14)
                wrapMode: Text.WrapAnywhere
                maximumLineCount: 12
                elide: Text.ElideRight
                textFormat: Text.StyledText
                color: view.ui.ink
                font.family: view.ui.mono
                font.pixelSize: 13
                text: {
                    if (!row.line && row.line !== "")
                        return "";
                    const source = view.json ? Code.lineText(row.line, 3000) : row.line;
                    const note = row.closed ? " … " + (row.line.open === "{" ? "}" : "]") : "";
                    return Code.highlight(source, view.language, view.ui.code) + (note ? '<font color="' + view.ui.code.comment + '">' + Code.escape(note) + "</font>" : "");
                }
            }
        }
    }
    Choices {
        id: menu
        property int at: 0
        ui: view.ui
        options: [{id: "value", label: "Copy value", glyph: "copy"}].concat(view.json ? [{id: "path", label: "Copy path", glyph: "copy"}, {id: "extract", label: "Save to a variable", glyph: "save", line: true}] : [])
        onPicked: id => {
            const line = view.lines[at];
            if (id === "value")
                view.copy(view.json ? Code.plainValue(view.lines, at) : line);
            else if (id === "path")
                view.copy(Code.pathOf(view.lines, at));
            else
                view.extract(Code.pathOf(view.lines, at), (line.key ?? "value").replace(/[^\w.-]/g, ""));
        }
    }
    Text {
        visible: view.working
        anchors.centerIn: parent
        text: "Formatting…"
        color: view.ui.muted
        font.pixelSize: 13
    }
}
