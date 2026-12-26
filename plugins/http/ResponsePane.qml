import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Code.js" as Code
import "Model.js" as Model

// What came back: body, headers, cookies, test results and how the exchange went.
ColumnLayout {
    id: pane
    required property var ui
    required property var service
    required property string requestId
    property bool compact: false
    readonly property var run: service.run(requestId)
    readonly property var response: run?.response ?? null
    readonly property bool stream: !!run && (run.stream || run.events.length > 0)
    property string section: "body"
    property string mode: "pretty"
    property bool searching: false
    property var difference: null
    readonly property string language: Code.language(response?.mime ?? "", response?.text ?? "")
    readonly property bool image: /^image\//.test(response?.mime ?? "")
    readonly property int failures: (response?.tests ?? []).filter(test => !test.ok).length
    spacing: 8
    onResponseChanged: {
        difference = null;
        if (response && (image || response.binary))
            mode = "preview";
        else if (response && mode === "preview" && language !== "html")
            mode = "pretty";
        if (response?.error)
            section = "body";
    }
    function find() {
        section = "body";
        if (mode === "preview")
            mode = "pretty";
        searching = true;
        search.forceActiveFocus();
        search.selectAll();
    }
    function saveBody() {
        const ext = {json: ".json", html: ".html", xml: ".xml"}[language] ?? ({"image/png": ".png", "image/jpeg": ".jpg", "image/svg+xml": ".svg", "application/pdf": ".pdf"})[response.mime] ?? ".txt";
        service.ask({action: "save", run: response.run, name: Model.label(Model.find(service.doc, requestId)).split("/").pop() + ext}, result => service.say(result.message));
    }

    component Plain: TextArea {
        readOnly: true
        selectByMouse: true
        textFormat: TextEdit.PlainText
        wrapMode: TextEdit.WrapAnywhere
        color: pane.ui.ink
        selectionColor: Qt.alpha(pane.ui.tone, 0.35)
        selectedTextColor: pane.ui.ink
        font.family: pane.ui.mono
        font.pixelSize: 13
        background: null
    }
    component Table: ListView {
        id: grid
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        delegate: Rectangle {
            id: cell
            required property var modelData
            width: ListView.view.width
            implicitHeight: pair.implicitHeight + 10
            radius: 6
            color: over.hovered ? Qt.alpha(pane.ui.ink, 0.045) : "transparent"
            HoverHandler { id: over }
            RowLayout {
                id: pair
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 8
                anchors.rightMargin: 12
                spacing: 12
                Text {
                    Layout.preferredWidth: 170
                    Layout.alignment: Qt.AlignTop
                    text: cell.modelData[0]
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: pane.ui.muted
                    font.pixelSize: 12
                }
                TextEdit {
                    Layout.fillWidth: true
                    readOnly: true
                    selectByMouse: true
                    text: String(cell.modelData[1]).slice(0, 5000)
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.WrapAnywhere
                    color: pane.ui.ink
                    selectionColor: Qt.alpha(pane.ui.tone, 0.35)
                    font.family: pane.ui.mono
                    font.pixelSize: 12
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        StatusLine {
            ui: pane.ui
            run: pane.run
        }
        Item { Layout.fillWidth: true }
        IconButton { visible: !!pane.response?.text && !pane.compact; ink: pane.ui.ink; glyph: "search"; tip: "Find in the response"; onClicked: pane.find() }
        IconButton {
            visible: !!pane.response?.text
            ink: pane.ui.ink
            glyph: "copy"
            tip: pane.response?.more ? "Copy the first megabyte" : "Copy the response"
            onClicked: { pane.service.copy(pane.response.text); pane.service.say("Response copied."); }
        }
        IconButton { visible: !!pane.response?.file; ink: pane.ui.ink; glyph: "download"; tip: "Save to a file…"; onClicked: pane.saveBody() }
        IconButton {
            id: compareButton
            visible: !!pane.response?.file && !pane.compact
            ink: pane.ui.ink
            tone: pane.ui.tone
            primary: !!pane.difference
            glyph: "compare"
            tip: "Compare with another response"
            onClicked: {
                if (pane.difference) {
                    pane.difference = null;
                    return;
                }
                pane.service.loadHistory();
                others.open();
            }
            Choices {
                id: others
                ui: pane.ui
                x: compareButton.width - width
                y: compareButton.height + 4
                width: 360
                options: {
                    const rows = pane.service.history.filter(row => row.body && row.id !== pane.response?.run).slice(0, 40);
                    return rows.length ? rows.map(row => ({id: row.id, label: row.method + " " + (row.name || row.url.replace(/^\w+:\/\/[^/]*/, "")), detail: row.status + " · " + Qt.formatTime(new Date(row.at), "HH:mm:ss")}))
                        : [{id: "", label: "No other stored responses yet"}];
                }
                onPicked: id => { if (id) pane.service.ask({action: "compare", left: id, right: pane.response.run}, result => { pane.section = "body"; pane.difference = result; }); }
            }
        }
    }
    RowLayout {
        visible: !!pane.response && !pane.stream && !pane.compact && !!pane.response.status
        Layout.fillWidth: true
        SegmentedTabs {
            ink: pane.ui.ink
            tone: pane.failures ? pane.ui.bad : pane.ui.tone
            current: pane.section
            model: [{id: "body", label: "Body"}, {id: "headers", label: "Headers", count: pane.response?.headers.length || undefined}, {id: "cookies", label: "Cookies", count: pane.response?.cookies.length || undefined},
                {id: "tests", label: "Tests", count: pane.response?.tests.length ? pane.response.tests.length - pane.failures + "/" + pane.response.tests.length : undefined}, {id: "details", label: "Details"}]
            onPicked: id => pane.section = id
        }
        Item { Layout.fillWidth: true }
        SegmentedTabs {
            visible: pane.section === "body" && !pane.difference && !pane.response?.binary
            ink: pane.ui.ink
            tone: pane.ui.tone
            current: pane.mode
            model: [{id: "pretty", label: "Pretty"}, {id: "raw", label: "Raw"}, {id: "preview", label: "Preview"}]
            onPicked: id => pane.mode = id
        }
    }
    RowLayout {
        visible: pane.searching && pane.section === "body" && !!pane.response?.text && pane.mode !== "preview"
        Layout.fillWidth: true
        spacing: 2
        Field {
            id: search
            Layout.fillWidth: true
            ui: pane.ui
            placeholderText: "Find in the response"
            Keys.onReturnPressed: event => content.item?.next?.(event.modifiers & Qt.ShiftModifier ? -1 : 1)
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
            Keys.onEscapePressed: { text = ""; pane.searching = false; }
            onTextChanged: if (text && pane.mode !== "pretty") pane.mode = "pretty"
        }
        Text {
            visible: !!search.text
            text: (content.item?.hits?.length ? content.item.hit + 1 : 0) + "/" + (content.item?.hits?.length ?? 0)
            color: pane.ui.muted
            font.pixelSize: 12
            Layout.rightMargin: 6
        }
        IconButton { ink: pane.ui.ink; glyph: "back"; tip: "Previous (Shift+Enter)"; onClicked: content.item?.next?.(-1) }
        IconButton { ink: pane.ui.ink; glyph: "chevron"; tip: "Next (Enter)"; onClicked: content.item?.next?.(1) }
        IconButton { ink: pane.ui.ink; glyph: "close"; tip: "Close"; onClicked: { search.text = ""; pane.searching = false; } }
    }
    Repeater {
        model: pane.run?.running ? [] : pane.response?.warnings ?? []
        Text {
            required property string modelData
            Layout.fillWidth: true
            text: modelData
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: pane.ui.warn
            font.pixelSize: 12
        }
    }
    Loader {
        id: content
        Layout.fillWidth: true
        Layout.fillHeight: true
        opacity: pane.run?.running && !pane.stream ? 0.45 : 1
        sourceComponent: pane.stream ? streamPart : !pane.response ? emptyPart : pane.response.error && !pane.response.status ? errorPart
            : pane.section === "headers" ? headersPart : pane.section === "cookies" ? cookiesPart : pane.section === "tests" ? testsPart : pane.section === "details" ? detailsPart
            : pane.difference ? diffPart : pane.response.error ? errorPart : !pane.response.file ? blankPart : pane.mode === "preview" || pane.response.binary ? previewPart : pane.mode === "raw" ? rawPart : prettyPart
    }

    Component {
        id: emptyPart
        Item {
            Column {
                anchors.centerIn: parent
                spacing: 6
                Text { anchors.horizontalCenter: parent.horizontalCenter; text: pane.run?.running ? "Waiting for the response…" : "No response yet"; color: pane.ui.muted; font.pixelSize: 14 }
                Text { visible: !pane.run?.running; anchors.horizontalCenter: parent.horizontalCenter; text: "Ctrl+Enter sends the request"; color: pane.ui.faint; font.pixelSize: 12 }
            }
        }
    }
    Component {
        id: blankPart
        Item { Text { anchors.centerIn: parent; text: "The response has no body"; color: pane.ui.muted; font.pixelSize: 13 } }
    }
    Component {
        id: errorPart
        ScrollView {
            id: errorScroll
            contentWidth: availableWidth
            ColumnLayout {
                width: errorScroll.availableWidth
                spacing: 6
                Text {
                    Layout.fillWidth: true
                    text: pane.response?.error.split("\n")[0] ?? ""
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: pane.ui.bad
                    font.pixelSize: 14
                    font.weight: Font.Medium
                }
                Text {
                    Layout.fillWidth: true
                    visible: !!text
                    text: [pane.response?.error.split("\n").slice(1).join("\n"), pane.response?.sent ? pane.response.sent.method + " " + pane.response.sent.url : ""].filter(Boolean).join("\n")
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    color: pane.ui.muted
                    font.family: pane.ui.mono
                    font.pixelSize: 12
                }
                Repeater {
                    model: pane.response?.logs ?? []
                    Text {
                        required property var modelData
                        Layout.fillWidth: true
                        text: modelData.text
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                        color: modelData.level === "error" ? pane.ui.bad : pane.ui.muted
                        font.family: pane.ui.mono
                        font.pixelSize: 12
                    }
                }
            }
        }
    }
    Component {
        id: prettyPart
        ColumnLayout {
            spacing: 4
            readonly property var hits: tree.hits
            readonly property int hit: tree.hit
            function next(by) { tree.next(by); }
            RowLayout {
                visible: tree.json && !pane.compact || !!pane.response?.more
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: pane.response?.more ? "Showing the first megabyte of " + Model.size(pane.response.size) + ". Save the response to see all of it." : "Right-click a line to copy its path or save it to a variable."
                    color: pane.response?.more ? pane.ui.warn : pane.ui.faint
                    font.pixelSize: 11
                    elide: Text.ElideRight
                }
                IconButton { visible: tree.json; ink: pane.ui.ink; glyph: "chevron-down"; label: "Expand all"; onClicked: tree.foldAll(false) }
                IconButton { visible: tree.json; ink: pane.ui.ink; glyph: "chevron"; label: "Collapse all"; onClicked: tree.foldAll(true) }
            }
            JsonView {
                id: tree
                Layout.fillWidth: true
                Layout.fillHeight: true
                ui: pane.ui
                text: pane.response?.text ?? ""
                language: pane.language
                query: pane.searching ? search.text : ""
                onCopy: text => { pane.service.copy(text); pane.service.say("Copied."); }
                onExtract: (path, name) => {
                    const item = Model.find(pane.service.doc, pane.requestId);
                    item.extract.push({source: "json", path, name, scope: "environment", secret: Model.SENSITIVE.test(name), enabled: true});
                    pane.service.changed();
                    pane.service.say("Added to Tests: " + path + " is saved to {{" + name + "}} from the next response on.");
                }
            }
        }
    }
    Component {
        id: rawPart
        ScrollView {
            contentWidth: availableWidth
            Plain {
                // Wrapping a very long text is the slow part, so the raw view keeps to its start.
                text: (pane.response?.text ?? "").slice(0, 200000) + ((pane.response?.text.length ?? 0) > 200000 ? "\n\n… Save the response to see the rest." : "")
                Accessible.name: "Raw response"
            }
        }
    }
    Component {
        id: previewPart
        Item {
            readonly property string source: "file://" + (pane.response?.file ?? "")
            Image {
                visible: pane.image
                anchors.fill: parent
                anchors.margins: 6
                source: pane.image ? parent.source : ""
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectFit
                sourceSize: Qt.size(1600, 1600)
                horizontalAlignment: Image.AlignHCenter
            }
            ScrollView {
                visible: pane.language === "html" && !pane.image && !pane.response?.binary
                anchors.fill: parent
                anchors.bottomMargin: 34
                contentWidth: availableWidth
                TextArea {
                    readOnly: true
                    textFormat: TextEdit.RichText
                    wrapMode: TextEdit.Wrap
                    color: pane.ui.ink
                    background: null
                    text: parent.visible ? Code.safeHtml((pane.response?.text ?? "").slice(0, 200000)) : ""
                }
            }
            Text {
                visible: !pane.image && (pane.response?.binary || pane.language !== "html")
                anchors.centerIn: parent
                text: pane.response?.binary ? (pane.response.mime || "Binary data") + ", " + Model.size(pane.response.size) : "There is no preview for this type"
                textFormat: Text.PlainText
                color: pane.ui.muted
                font.pixelSize: 13
            }
            RowLayout {
                anchors.bottom: parent.bottom
                width: parent.width
                Text {
                    Layout.fillWidth: true
                    text: pane.language === "html" && !pane.image ? "Text and structure only. Nothing is loaded from the network." : ""
                    color: pane.ui.faint
                    font.pixelSize: 11
                }
                IconButton { ink: pane.ui.ink; glyph: "download"; label: "Save…"; onClicked: pane.saveBody() }
            }
        }
    }
    Component {
        id: headersPart
        Table { model: pane.response?.headers ?? [] }
    }
    Component {
        id: cookiesPart
        ColumnLayout {
            Text { visible: !pane.response?.cookies.length; text: "This response set no cookies"; color: pane.ui.muted; font.pixelSize: 13 }
            Table {
                Layout.fillWidth: true
                Layout.fillHeight: true
                model: (pane.response?.cookies ?? []).map(cookie => [cookie.name, cookie.value + (cookie.attributes ? "\n" + cookie.attributes : "")])
            }
        }
    }
    Component {
        id: testsPart
        ScrollView {
            id: testScroll
            contentWidth: availableWidth
            ColumnLayout {
                width: testScroll.availableWidth
                spacing: 6
                Text { visible: !pane.response?.tests.length; text: "Add assertions or scripts under Tests and Scripts in the request"; color: pane.ui.muted; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                Repeater {
                    model: pane.response?.tests ?? []
                    RowLayout {
                        id: result
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8
                        LineIcon { Layout.alignment: Qt.AlignTop; Layout.topMargin: 2; width: 13; height: 13; name: result.modelData.ok ? "check" : "close"; color: result.modelData.ok ? pane.ui.good : pane.ui.bad }
                        Text {
                            Layout.fillWidth: true
                            text: result.modelData.name + (result.modelData.detail ? "\n" + result.modelData.detail : "")
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: result.modelData.ok ? pane.ui.ink : pane.ui.bad
                            font.pixelSize: 13
                        }
                    }
                }
                SectionLabel { visible: !!pane.response?.saved.length; Layout.topMargin: 8; ink: pane.ui.ink; title: "Saved" }
                Repeater {
                    model: pane.response?.saved ?? []
                    Text {
                        required property var modelData
                        text: modelData.name + (modelData.value === null ? " removed from the " : " saved to the ") + modelData.scope + (modelData.secret ? ", in the keyring" : "")
                        textFormat: Text.PlainText
                        color: pane.ui.ink
                        font.pixelSize: 13
                    }
                }
                SectionLabel { visible: !!pane.response?.logs.length; Layout.topMargin: 8; ink: pane.ui.ink; title: "Console" }
                Repeater {
                    model: pane.response?.logs ?? []
                    Text {
                        required property var modelData
                        Layout.fillWidth: true
                        text: modelData.text
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                        color: modelData.level === "error" ? pane.ui.bad : modelData.level === "warn" ? pane.ui.warn : pane.ui.ink
                        font.family: pane.ui.mono
                        font.pixelSize: 12
                    }
                }
            }
        }
    }
    Component {
        id: detailsPart
        Table {
            model: {
                const response = pane.response, sent = response?.sent, timing = response?.timings;
                if (!sent)
                    return [];
                const rows = [["Request", sent.method + " " + sent.url]];
                for (const hop of response.redirects)
                    rows.push(["Redirect " + hop.status, hop.url]);
                rows.push(["Protocol", [response.version, response.remote].filter(Boolean).join("  ·  ")]);
                if (timing) {
                    rows.push(["DNS lookup", Model.duration(timing.dns)], ["Connected after", Model.duration(timing.connect)]);
                    if (timing.tls)
                        rows.push(["TLS ready after", Model.duration(timing.tls)]);
                    rows.push(["First byte after", Model.duration(timing.firstByte)], ["Total", Model.duration(timing.total)]);
                }
                rows.push(["Transferred", Model.size(response.wireSize ?? 0) + (response.wireSize !== response.size ? ", " + Model.size(response.size) + " decoded" : "")]);
                for (const [name, value] of sent.headers)
                    rows.push(["↑ " + name, value]);
                if (sent.body)
                    rows.push(["↑ Body", sent.body]);
                return rows;
            }
        }
    }
    Component {
        id: diffPart
        ColumnLayout {
            spacing: 6
            Text {
                text: pane.difference.lines.length ? pane.difference.removed + " lines only in the other response, " + pane.difference.added + " only in this one" : "Both responses have the same content"
                color: pane.ui.muted
                font.pixelSize: 12
            }
            ListView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: pane.difference.lines
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                delegate: Rectangle {
                    id: change
                    required property var modelData
                    readonly property color shade: modelData.kind === "+" ? pane.ui.good : modelData.kind === "-" ? pane.ui.bad : pane.ui.ink
                    width: ListView.view.width
                    implicitHeight: words.implicitHeight + 3
                    color: "+-".includes(modelData.kind) ? Qt.alpha(shade, 0.12) : "transparent"
                    Text {
                        id: words
                        x: 8
                        width: parent.width - 20
                        text: (change.modelData.kind === "@" ? "" : change.modelData.kind + " ") + change.modelData.text.slice(0, 2000)
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                        color: change.modelData.kind === "@" ? pane.ui.faint : change.shade
                        font.family: pane.ui.mono
                        font.pixelSize: 12
                    }
                }
            }
        }
    }
    Component {
        id: streamPart
        ColumnLayout {
            spacing: 8
            readonly property bool socket: Model.find(pane.service.doc, pane.requestId)?.kind === "ws"
            Text {
                visible: !!pane.response?.error
                Layout.fillWidth: true
                text: pane.response?.error ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: pane.ui.bad
                font.pixelSize: 13
            }
            ListView {
                id: feed
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                model: pane.run?.events ?? []
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                // The list is replaced with each batch: stay at the newest message unless the reader scrolled up.
                property bool stick: true
                onMovementEnded: stick = atYEnd
                onModelChanged: if (stick) Qt.callLater(positionViewAtEnd)
                delegate: Rectangle {
                    id: event
                    required property var modelData
                    width: ListView.view.width - 10
                    implicitHeight: said.implicitHeight + 10
                    radius: 7
                    color: modelData.way === "out" ? Qt.alpha(pane.ui.tone, 0.1) : modelData.way === "system" ? "transparent" : Qt.alpha(pane.ui.ink, 0.04)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8
                        Text { Layout.alignment: Qt.AlignTop; Layout.topMargin: 5; text: event.modelData.way === "out" ? "↑" : event.modelData.way === "in" ? "↓" : "·"; color: event.modelData.way === "out" ? pane.ui.tone : pane.ui.good; font.pixelSize: 13; font.bold: true }
                        TextEdit {
                            id: said
                            Layout.fillWidth: true
                            readOnly: true
                            selectByMouse: true
                            text: event.modelData.text.slice(0, 8000)
                            textFormat: TextEdit.PlainText
                            wrapMode: TextEdit.WrapAnywhere
                            color: event.modelData.way === "system" ? pane.ui.muted : pane.ui.ink
                            selectionColor: Qt.alpha(pane.ui.tone, 0.35)
                            font.family: pane.ui.mono
                            font.pixelSize: 12
                        }
                        Text {
                            Layout.alignment: Qt.AlignTop
                            Layout.topMargin: 6
                            text: [event.modelData.event, Qt.formatTime(new Date(event.modelData.time), "HH:mm:ss.zzz")].filter(Boolean).join("  ")
                            textFormat: Text.PlainText
                            color: pane.ui.faint
                            font.pixelSize: 10
                        }
                    }
                }
                Text { anchors.centerIn: parent; visible: !feed.count; text: pane.run?.open ? "Connected. Waiting for messages…" : pane.run?.running ? "Connecting…" : "No messages"; color: pane.ui.muted; font.pixelSize: 13 }
            }
            RowLayout {
                visible: parent.socket
                Layout.fillWidth: true
                spacing: 6
                Field {
                    id: compose
                    Layout.fillWidth: true
                    enabled: !!pane.run?.open
                    ui: pane.ui
                    code: !!text
                    placeholderText: "Message"
                    onAccepted: {
                        pane.service.message(pane.requestId, text);
                        text = "";
                    }
                }
                IconButton { enabled: !!pane.run?.open; ink: pane.ui.ink; tone: pane.ui.tone; primary: true; glyph: "comment"; label: "Send"; onClicked: compose.accepted() }
            }
        }
    }
}
