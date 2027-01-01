import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import "../../components"

ToolButton {
    id: tile
    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
    required property var host
    readonly property var service: host.service
    readonly property bool light: host.background.hslLightness > 0.5
    // The Notes yellow.
    readonly property color tone: light ? "#a87800" : "#f5cb3d"
    readonly property color muted: Qt.alpha(host.ink, 0.55)
    readonly property int dockExtraWidth: host.screenWidth < 1000 ? 0 : 58
    readonly property bool compact: host.vertical || host.compact === true || !dockExtraWidth
    readonly property bool keepOpen: panel.visible
    readonly property int count: service?.count ?? 0
    Accessible.name: Tr.t("Notes") + ", " + Tr.n(count, "1 note", "%1 notes")
    implicitWidth: compact ? host.edge : host.edge + dockExtraWidth
    implicitHeight: host.edge
    padding: Math.min(5, Math.max(0, (host.edge - 18) / 2))
    onClicked: panel.visible = !panel.visible

    function startOfDay(time) {
        const date = new Date(time);
        date.setHours(0, 0, 0, 0);
        return date.getTime();
    }
    function daysAgo(time) {
        return Math.round((startOfDay(Date.now()) - startOfDay(time)) / 86400000);
    }
    // The list's date column: time today, weekday this week, a short date before that.
    function listDate(time, groupName = "") {
        const days = daysAgo(time);
        const date = new Date(time);
        return days === 0 || groupName === "Yesterday" ? Qt.formatTime(date, "HH:mm") : days === 1 ? Tr.t("Yesterday") : days < 7 ? Tr.date(date, "dddd")
            : Tr.date(date, "dd/MM/yy");
    }
    function section(note) {
        if (note.pinned)
            return "Pinned";
        const days = daysAgo(note.updated);
        if (days === 0)
            return "Today";
        if (days === 1)
            return "Yesterday";
        if (days < 7)
            return "Previous 7 days";
        if (days < 30)
            return "Previous 30 days";
        const date = new Date(note.updated);
        return date.getFullYear() === new Date().getFullYear() ? Tr.date(date, "MMMM") : String(date.getFullYear());
    }

    // A sticky note: a square with a folded corner and a few lines of writing.
    component NoteMark: Item {
        id: mark
        property int badge: 0
        Canvas {
            anchors.fill: parent
            antialiasing: true
            property color tone: tile.tone
            property color ink: tile.host.ink
            onToneChanged: requestPaint()
            onInkChanged: requestPaint()
            onWidthChanged: requestPaint()
            onPaint: {
                const c = getContext("2d");
                const s = width;
                const r = s * 0.2;
                const fold = s * 0.3;
                c.reset();
                c.beginPath();
                c.moveTo(r, 0);
                c.lineTo(s - r, 0);
                c.arcTo(s, 0, s, r, r);
                c.lineTo(s, s - fold);
                c.lineTo(s - fold, s);
                c.lineTo(r, s);
                c.arcTo(0, s, 0, s - r, r);
                c.lineTo(0, r);
                c.arcTo(0, 0, r, 0, r);
                c.closePath();
                c.fillStyle = Qt.alpha(tone, 0.2);
                c.fill();
                c.strokeStyle = tone;
                c.lineWidth = Math.max(1.5, s * 0.06);
                c.lineJoin = "round";
                c.stroke();
                c.beginPath();
                c.moveTo(s, s - fold);
                c.lineTo(s - fold, s - fold);
                c.lineTo(s - fold, s);
                c.closePath();
                c.fillStyle = tone;
                c.fill();
                c.strokeStyle = Qt.alpha(ink, 0.7);
                c.lineCap = "round";
                c.lineWidth = Math.max(1.2, s * 0.055);
                c.beginPath();
                c.moveTo(s * 0.24, s * 0.3);
                c.lineTo(s * 0.76, s * 0.3);
                c.moveTo(s * 0.24, s * 0.48);
                c.lineTo(s * 0.7, s * 0.48);
                c.moveTo(s * 0.24, s * 0.66);
                c.lineTo(s * 0.5, s * 0.66);
                c.stroke();
            }
        }
        Rectangle {
            visible: mark.badge > 0
            x: parent.width - width * 0.7
            y: -height * 0.3
            width: Math.max(height, badgeText.implicitWidth + 6)
            height: Math.max(10, Math.round(parent.height * 0.44))
            radius: height / 2
            color: tile.tone
            border.width: height < 12 ? 0.5 : 1.5
            border.color: tile.host.background
            Text {
                id: badgeText
                anchors.centerIn: parent
                text: mark.badge > 9 ? "9+" : mark.badge
                color: tile.host.background
                font.pixelSize: Math.max(8, Math.round(parent.height * 0.62))
                font.weight: Font.Bold
            }
        }
    }

    contentItem: RowLayout {
        spacing: 6
        NoteMark {
            Layout.alignment: Qt.AlignCenter
            Layout.preferredWidth: Math.min(27, Math.max(18, tile.host.edge - 12))
            Layout.preferredHeight: Layout.preferredWidth
            badge: tile.compact ? tile.count : 0
        }
        ColumnLayout {
            visible: !tile.compact
            Layout.fillWidth: true
            spacing: 0
            Text {
                text: Tr.t("Notes")
                font.pixelSize: 10
                color: tile.muted
            }
            Text {
                Layout.fillWidth: true
                text: tile.count ? Tr.n(tile.count, "1 note", "%1 notes") : Tr.t("Empty")
                elide: Text.ElideRight
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: tile.host.ink
            }
        }
    }
    background: TileFace {
        ink: tile.host.ink
        surface: tile.host.background
        tone: tile.tone
        hovered: tile.hovered
        active: tile.keepOpen
        focused: tile.visualFocus
        raised: tile.host.cfg.tileFill === "raised"
        vertical: tile.host.vertical
        leftEdge: tile.host.leftEdge
        topEdge: tile.host.topEdge === true
    }

    DockPanel {
        id: panel
        tile: tile
        host: tile.host
        preferredWidth: 880
        maxHeight: 700
        fixedHeight: 680
        title: Tr.t("Notes")
        subtitle: !tile.service?.loaded ? Tr.t("Loading…") : tile.service?.error || (tile.count ? Tr.n(tile.count, "1 note", "%1 notes") : Tr.t("No notes yet"))
        leading: NoteMark {
            width: 34
            height: 34
        }
        trailing: [
            IconButton {
                visible: panel.view === "trash"
                ink: tile.host.ink
                tone: tile.tone
                primary: true
                glyph: "restart"
                label: Tr.t("Recover")
                enabled: !!panel.current
                onClicked: panel.recover()
            },
            IconButton {
                visible: panel.view === "notes"
                ink: tile.host.ink
                tone: tile.tone
                glyph: panel.current?.pinned ? "pinned" : "pin"
                primary: !!panel.current?.pinned
                tip: panel.current?.pinned ? Tr.t("Unpin note") : Tr.t("Pin note")
                enabled: !!panel.current
                onClicked: {
                    panel.flush();
                    tile.service.togglePin(panel.selected);
                }
            },
            IconButton {
                ink: tile.host.ink
                glyph: panel.copied ? "check" : "copy"
                tip: Tr.t("Copy note")
                enabled: !!panel.current?.text.trim()
                onClicked: {
                    panel.flush();
                    tile.service.copy(panel.selected);
                    panel.copied = true;
                    copiedReset.restart();
                }
            },
            IconButton {
                ink: tile.host.ink
                danger: true
                glyph: "trash"
                tip: panel.view === "trash" ? Tr.t("Delete forever") : Tr.t("Delete note")
                label: panel.confirm === "erase" ? Tr.t("Delete forever?") : ""
                enabled: !!panel.current
                onClicked: {
                    if (panel.view === "trash" && panel.confirm !== "erase")
                        panel.confirm = "erase";
                    else
                        panel.deleteCurrent();
                }
            },
            IconButton {
                ink: tile.host.ink
                tone: tile.tone
                primary: true
                glyph: "edit"
                tip: Tr.t("New note (Ctrl+N)")
                enabled: !!tile.service?.loaded
                onClicked: panel.compose()
            }
        ]

        // "" is a new note that is not saved until it has text.
        property string selected: ""
        property bool loading: false
        property bool dirty: false
        property bool copied: false
        property string query: ""
        // "notes" or "trash" (Recently Deleted).
        property string view: "notes"
        // Two-step actions in Recently Deleted: "erase" one note, or "empty" them all.
        property string confirm: ""
        onSelectedChanged: confirm = ""
        readonly property var current: tile.service && selected ? tile.service.items.find(item => item.id === selected) ?? null : null
        readonly property var groups: {
            const notes = (view === "trash" ? tile.service?.trash : tile.service?.sorted) ?? [];
            const words = query.trim().toLowerCase().split(/\s+/).filter(word => word);
            const result = [];
            for (const note of notes) {
                if (words.length && !words.every(word => note.text.toLowerCase().includes(word)))
                    continue;
                const name = view === "trash" ? tile.section({updated: note.deleted}) : tile.section(note);
                if (!result.length || result[result.length - 1].name !== name)
                    result.push({name, notes: []});
                result[result.length - 1].notes.push(note);
            }
            return result;
        }

        function composed() {
            const head = titleField.text.replace(/\n/g, " ");
            return body.text ? head + "\n" + body.text : head;
        }
        function load(note) {
            loading = true;
            const text = note?.text ?? "";
            const split = text.indexOf("\n");
            titleField.text = split < 0 ? text : text.slice(0, split);
            body.text = split < 0 ? "" : text.slice(split + 1);
            page.contentY = 0;
            loading = false;
        }
        function flush() {
            saveTimer.stop();
            if (!dirty || !tile.service)
                return;
            dirty = false;
            if (selected)
                tile.service.update(selected, composed());
            else
                selected = tile.service.add(composed());
        }
        function open(id) {
            if (id === selected)
                return;
            flush();
            selected = id;
            tile.service.prune();
            load(current);
        }
        function newNote() {
            flush();
            selected = "";
            tile.service.prune();
            load(null);
            query = "";
            search.text = "";
            titleField.forceActiveFocus();
        }
        function showView(next) {
            flush();
            tile.service.prune();
            view = next;
            confirm = "";
            query = "";
            search.text = "";
            const first = (next === "trash" ? tile.service.trash : tile.service.sorted)[0];
            selected = first?.id ?? "";
            load(first);
        }
        function recover() {
            const id = selected;
            tile.service.restore(id);
            showView("notes");
            selected = id;
            load(current);
        }
        function deleteCurrent() {
            saveTimer.stop();
            dirty = false;
            const notes = view === "trash" ? tile.service.trash : tile.service.sorted;
            const index = notes.findIndex(note => note.id === selected);
            // A note with no text is not worth keeping in Recently Deleted.
            if (view === "trash" || !current?.text.trim())
                tile.service.erase(selected);
            else
                tile.service.remove(selected);
            const next = notes.filter(note => note.id !== selected)[Math.min(index, notes.length - 2)];
            selected = next?.id ?? "";
            load(next);
        }
        function edited() {
            if (loading)
                return;
            dirty = true;
            saveTimer.restart();
        }
        onVisibleChanged: if (visible && tile.service) {
            view = "notes";
            confirm = "";
            const keep = selected && !tile.service.find(selected)?.deleted && tile.service.find(selected);
            const first = tile.service.sorted[0];
            selected = keep ? selected : first?.id ?? "";
            load(keep ? current : first);
        }
        onDismissed: {
            flush();
            tile.service?.prune();
            query = "";
            search.text = "";
        }
        onAcceptsKeyboardChanged: if (acceptsKeyboard && view === "notes") {
            if (selected) {
                body.forceActiveFocus();
                body.cursorPosition = body.length;
            } else {
                titleField.forceActiveFocus();
            }
        }
        Timer {
            id: saveTimer
            interval: 400
            onTriggered: panel.flush()
        }
        Timer {
            id: copiedReset
            interval: 1400
            onTriggered: panel.copied = false
        }
        Shortcut {
            sequence: "Ctrl+N"
            enabled: panel.visible
            onActivated: panel.compose()
        }
        // New notes are written in Notes, not in Recently Deleted.
        function compose() {
            if (view !== "notes")
                showView("notes");
            newNote();
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // The note list.
            ColumnLayout {
                // Fixed width: its children fill it, which would otherwise make the list take the whole panel.
                Layout.fillWidth: false
                Layout.preferredWidth: 270
                Layout.maximumWidth: 270
                Layout.fillHeight: true
                spacing: 10
                TextField {
                    id: search
                    Layout.fillWidth: true
                    implicitHeight: 30
                    leftPadding: 30
                    rightPadding: 8
                    verticalAlignment: TextInput.AlignVCenter
                    placeholderText: Tr.t("Search")
                    placeholderTextColor: tile.muted
                    color: tile.host.ink
                    selectByMouse: true
                    Accessible.name: Tr.t("Search notes")
                    onTextChanged: panel.query = text
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && !!text
                    Keys.onEscapePressed: text = ""
                    background: Rectangle {
                        radius: 8
                        color: Qt.alpha(tile.host.ink, search.activeFocus ? 0.08 : 0.05)
                        border.color: search.activeFocus ? Qt.alpha(tile.tone, 0.8) : "transparent"
                    }
                    LineIcon {
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 13
                        height: 13
                        name: "search"
                        color: tile.muted
                    }
                }
                RowLayout {
                    visible: panel.view === "trash"
                    Layout.fillWidth: true
                    Layout.leftMargin: 10
                    spacing: 6
                    Text {
                        Layout.fillWidth: true
                        text: panel.confirm === "empty" ? Tr.t("Delete every note here forever?")
                            : Tr.t("Notes are deleted forever after %1 days.").arg(tile.service?.keepDays ?? 30)
                        color: panel.confirm === "empty" ? (tile.light ? "#b03a3a" : "#ff9e9e") : tile.muted
                        font.pixelSize: 11
                        wrapMode: Text.WordWrap
                    }
                    IconButton {
                        visible: panel.confirm === "empty"
                        ink: tile.host.ink
                        label: Tr.t("Cancel")
                        glyph: "close"
                        onClicked: panel.confirm = ""
                    }
                    IconButton {
                        ink: tile.host.ink
                        danger: true
                        glyph: "trash"
                        label: panel.confirm === "empty" ? Tr.t("Delete all") : Tr.portuguese ? "Esvaziar" : Tr.t("Empty") // the verb
                        enabled: (tile.service?.trash.length ?? 0) > 0
                        onClicked: {
                            if (panel.confirm !== "empty") {
                                panel.confirm = "empty";
                                return;
                            }
                            tile.service.emptyTrash();
                            panel.showView("trash");
                        }
                    }
                }
                ScrollView {
                    id: listScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: availableWidth
                    clip: true
                    ColumnLayout {
                        width: listScroll.availableWidth
                        spacing: 0
                        NoteRow {
                            visible: panel.view === "notes" && !panel.selected && !panel.query.trim()
                            Layout.bottomMargin: 6
                            title: titleField.text.trim() || Tr.t("New note")
                            date: tile.listDate(Date.now())
                            preview: body.text.split("\n").map(line => line.trim()).find(line => line) || Tr.t("No additional text")
                            selected: true
                        }
                        Text {
                            visible: !panel.groups.length && (panel.view === "trash" || !!panel.query.trim() || !!panel.selected)
                            Layout.fillWidth: true
                            Layout.topMargin: 16
                            text: panel.query.trim() ? Tr.t("No notes match “%1”").arg(panel.query.trim())
                                : panel.view === "trash" ? Tr.t("Nothing in Recently Deleted") : Tr.t("No notes yet")
                            textFormat: Text.PlainText
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            color: tile.muted
                            font.pixelSize: 13
                        }
                        Repeater {
                            model: panel.groups
                            delegate: ColumnLayout {
                                id: group
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.bottomMargin: 18
                                spacing: 0
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.bottomMargin: 5
                                    implicitHeight: 30
                                    radius: 6
                                    color: Qt.alpha(tile.host.ink, tile.light ? 0.075 : 0.10)
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 9
                                        anchors.rightMargin: 11
                                        spacing: 7
                                        Rectangle {
                                            implicitWidth: 3
                                            implicitHeight: 14
                                            radius: 1.5
                                            color: tile.tone
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            text: Tr.t(group.modelData.name)
                                            elide: Text.ElideRight
                                            color: tile.host.ink
                                            font.pixelSize: 13
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            text: group.modelData.notes.length
                                            color: Qt.alpha(tile.host.ink, 0.7)
                                            font.pixelSize: 12
                                            font.weight: Font.Medium
                                            font.features: { "tnum": 1 }
                                        }
                                    }
                                }
                                Repeater {
                                    model: group.modelData.notes
                                    delegate: NoteRow {
                                        required property var modelData
                                        required property int index
                                        title: tile.service.title(modelData) || Tr.t("New note")
                                        date: tile.listDate(panel.view === "trash" ? modelData.deleted : modelData.updated, group.modelData.name)
                                        preview: tile.service.preview(modelData) || Tr.t("No additional text")
                                        selected: modelData.id === panel.selected
                                        // Hairlines between rows, hidden around the selection, as in Notes.
                                        divider: index < group.modelData.notes.length - 1 && !selected
                                            && group.modelData.notes[index + 1].id !== panel.selected
                                        onPicked: Qt.callLater(panel.open, modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }
                // The other folder: Recently Deleted from Notes, and back.
                FolderRow {
                    glyph: panel.view === "trash" ? "back" : "trash"
                    name: panel.view === "trash" ? Tr.t("Notes") : Tr.t("Recently Deleted")
                    count: panel.view === "trash" ? tile.count : tile.service?.trash.length ?? 0
                    onPicked: Qt.callLater(panel.showView, panel.view === "trash" ? "notes" : "trash")
                }
            }

            Rectangle {
                Layout.fillHeight: true
                Layout.leftMargin: 14
                implicitWidth: 1
                color: Qt.alpha(tile.host.ink, 0.1)
            }

            // The page: no fill of its own, so the panel's glass shows through.
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
            Text {
                anchors.centerIn: parent
                visible: !sheet.visible
                text: Tr.t("No notes in Recently Deleted")
                color: tile.muted
                font.pixelSize: 14
            }
            Flickable {
                id: page
                anchors.fill: parent
                contentWidth: width
                contentHeight: sheet.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                function reveal(item, rect) {
                    const top = item.mapToItem(sheet, 0, rect.y).y - 8;
                    const bottom = top + rect.height + 24;
                    if (top < contentY)
                        contentY = Math.max(0, top);
                    else if (bottom > contentY + height)
                        contentY = bottom - height;
                }
                ColumnLayout {
                    id: sheet
                    visible: panel.view === "notes" || !!panel.current
                    width: page.width
                    spacing: 4
                    Rectangle {
                        visible: panel.view === "trash"
                        Layout.fillWidth: true
                        Layout.leftMargin: 20
                        Layout.rightMargin: 20
                        Layout.bottomMargin: 6
                        implicitHeight: bannerRow.implicitHeight + 16
                        radius: 9
                        color: Qt.alpha(tile.tone, 0.14)
                        RowLayout {
                            id: bannerRow
                            anchors.fill: parent
                            anchors.margins: 8
                            anchors.leftMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: {
                                    const days = panel.current ? tile.service.daysLeft(panel.current) : 0;
                                    return Tr.n(Math.max(1, days), "Recover this note to edit it. It will be deleted forever within a day.", "Recover this note to edit it. It will be deleted forever in %1 days.");
                                }
                                color: tile.host.ink
                                font.pixelSize: 12
                                wrapMode: Text.WordWrap
                            }
                            IconButton {
                                ink: tile.host.ink
                                tone: tile.tone
                                primary: true
                                glyph: "restart"
                                label: Tr.t("Recover")
                                onClicked: panel.recover()
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        Layout.bottomMargin: 10
                        horizontalAlignment: Text.AlignHCenter
                        readonly property string when: Tr.date(new Date((panel.view === "trash" ? panel.current?.deleted : panel.current?.updated) ?? Date.now()), Tr.portuguese ? "d MMMM yyyy 'às' HH:mm" : "d MMMM yyyy 'at' HH:mm")
                        text: panel.view === "trash" ? Tr.t("Deleted %1").arg(when) : when
                        color: tile.muted
                        font.pixelSize: 11
                    }
                    TextField {
                        id: titleField
                        Layout.fillWidth: true
                        leftPadding: 28
                        rightPadding: 28
                        topPadding: 0
                        bottomPadding: 4
                        readOnly: panel.view === "trash"
                        placeholderText: Tr.t("Title")
                        placeholderTextColor: Qt.alpha(tile.host.ink, 0.3)
                        color: tile.host.ink
                        selectByMouse: true
                        font.pixelSize: 24
                        font.weight: Font.Bold
                        maximumLength: 300
                        Accessible.name: Tr.t("Note title")
                        background: Item {}
                        onTextChanged: panel.edited()
                        onAccepted: {
                            body.forceActiveFocus();
                            body.cursorPosition = 0;
                        }
                        Keys.onDownPressed: {
                            body.forceActiveFocus();
                            body.cursorPosition = 0;
                        }
                    }
                    TextArea {
                        id: body
                        Layout.fillWidth: true
                        // Fills the page, so a click anywhere below the text lands in it.
                        Layout.preferredHeight: Math.max(implicitHeight, page.height - y)
                        leftPadding: 28
                        rightPadding: 28
                        topPadding: 4
                        bottomPadding: 24
                        wrapMode: TextEdit.Wrap
                        readOnly: panel.view === "trash"
                        placeholderText: panel.view === "trash" ? "" : Tr.t("Start writing")
                        placeholderTextColor: Qt.alpha(tile.host.ink, 0.3)
                        color: tile.host.ink
                        selectByMouse: true
                        font.pixelSize: 15
                        Accessible.name: Tr.t("Note text")
                        background: Item {}
                        onTextChanged: {
                            if (length > (tile.service?.maxLength ?? 10000))
                                remove(tile.service.maxLength, length);
                            panel.edited();
                        }
                        onCursorRectangleChanged: if (activeFocus)
                            page.reveal(body, cursorRectangle)
                        Keys.onPressed: event => {
                            // Backspace or Up from the start goes back to the title.
                            if ((event.key === Qt.Key_Backspace || event.key === Qt.Key_Up) && cursorPosition === 0 && !selectedText) {
                                titleField.forceActiveFocus();
                                titleField.cursorPosition = titleField.length;
                                event.accepted = true;
                            }
                        }
                    }
                }
            }
            }
        }
    }

    component FolderRow: Rectangle {
        id: folder
        required property string glyph
        required property string name
        property int count: 0
        signal picked
        Layout.fillWidth: true
        implicitHeight: 34
        radius: 8
        color: hover.hovered ? Qt.alpha(tile.host.ink, 0.06) : "transparent"
        border.color: Qt.alpha(tile.host.ink, 0.08)
        Accessible.role: Accessible.Button
        Accessible.name: name
        HoverHandler { id: hover }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: folder.picked()
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 12
            spacing: 8
            LineIcon {
                width: 14
                height: 14
                name: folder.glyph
                color: tile.tone
            }
            Text {
                Layout.fillWidth: true
                text: folder.name
                color: tile.host.ink
                font.pixelSize: 13
                font.weight: Font.Medium
            }
            Text {
                visible: folder.count > 0
                text: folder.count
                color: tile.muted
                font.pixelSize: 12
                font.features: { "tnum": 1 }
            }
        }
    }

    component NoteRow: Rectangle {
        id: row
        property string title
        property string date
        property string preview
        property bool selected: false
        property bool divider: false
        signal picked
        Layout.fillWidth: true
        implicitHeight: rowColumn.implicitHeight + 16
        radius: 8
        color: selected ? Qt.alpha(tile.tone, tile.light ? 0.3 : 0.34) : hover.hovered ? Qt.alpha(tile.host.ink, 0.05) : "transparent"
        Accessible.role: Accessible.ListItem
        Accessible.name: title
        HoverHandler { id: hover }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: row.picked()
        }
        ColumnLayout {
            id: rowColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 2
            Text {
                Layout.fillWidth: true
                text: row.title
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: tile.host.ink
                font.pixelSize: 13
                font.weight: Font.Bold
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: row.date
                    color: Qt.alpha(tile.host.ink, row.selected ? 0.8 : 0.68)
                    font.pixelSize: 12
                    font.features: { "tnum": 1 }
                }
                Text {
                    Layout.fillWidth: true
                    text: row.preview
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Qt.alpha(tile.host.ink, row.selected ? 0.76 : 0.63)
                    font.pixelSize: 12
                }
            }
        }
        Rectangle {
            visible: row.divider
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            height: 1
            color: Qt.alpha(tile.host.ink, 0.08)
        }
    }
}
