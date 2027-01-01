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
    readonly property color tone: light ? "#875a05" : "#f2c66d"
    readonly property color danger: light ? "#b03a3a" : "#ff9e9e"
    readonly property color muted: Qt.alpha(host.ink, 0.66)
    readonly property int dockExtraWidth: host.screenWidth < 1000 ? 0 : 62
    readonly property bool compact: host.vertical || host.compact === true || !dockExtraWidth
    readonly property bool keepOpen: panel.visible
    readonly property int pendingCount: service?.pendingCount ?? 0
    readonly property int overdueCount: service?.overdue.length ?? 0
    Accessible.name: Tr.t("Reminders") + ", " + Tr.t("%1 to do").arg(pendingCount) + (overdueCount ? ", " + Tr.t("%1 overdue").arg(overdueCount) : "")
    implicitWidth: compact ? host.edge : host.edge + dockExtraWidth
    implicitHeight: host.edge
    padding: Math.min(5, Math.max(0, (host.edge - 18) / 2))
    onClicked: panel.visible = !panel.visible
    function dayTitle(day) {
        if (day === service.today)
            return Tr.t("Today");
        const date = new Date(day + "T12:00:00");
        const yesterday = new Date();
        yesterday.setDate(yesterday.getDate() - 1);
        if (day === service.dayKey(yesterday))
            return Tr.t("Yesterday");
        return Tr.date(date, date.getFullYear() === new Date().getFullYear() ? "ddd, d MMM" : "ddd, d MMM yyyy");
    }

    // A desk-calendar page: a binding strip in the reminder tone and the day of the month.
    component DayMark: Rectangle {
        id: mark
        property int badge: 0
        property bool alert: false
        radius: width * 0.24
        color: Qt.alpha(tile.tone, 0.13)
        clip: false
        Rectangle {
            width: parent.width
            height: Math.max(4, parent.height * 0.22)
            radius: mark.radius
            color: tile.tone
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: parent.height / 2
                color: tile.tone
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: parent.height * 0.1
            text: Tr.date(new Date((tile.service?.today ?? "") + "T12:00:00"), "d")
            color: tile.host.ink
            font.pixelSize: Math.round(parent.height * 0.46)
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
        Rectangle {
            visible: mark.badge > 0
            x: parent.width - width * 0.7
            y: -height * 0.3
            width: Math.max(height, badgeText.implicitWidth + 6)
            height: Math.max(10, Math.round(parent.height * 0.44))
            radius: height / 2
            color: mark.alert ? tile.danger : tile.tone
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
        DayMark {
            Layout.alignment: Qt.AlignCenter
            Layout.preferredWidth: Math.min(29, Math.max(18, tile.host.edge - 10))
            Layout.preferredHeight: Layout.preferredWidth
            badge: tile.compact ? tile.pendingCount : 0
            alert: tile.overdueCount > 0
        }
        ColumnLayout {
            visible: !tile.compact
            Layout.fillWidth: true
            spacing: 0
            Text {
                text: Tr.t("Reminders")
                font.pixelSize: 10
                color: tile.muted
            }
            Text {
                Layout.fillWidth: true
                text: tile.pendingCount ? Tr.t("%1 to do").arg(tile.pendingCount) : Tr.t("All done")
                elide: Text.ElideRight
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: tile.overdueCount ? tile.danger : tile.host.ink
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

    component ReminderField: TextField {
        id: field
        property bool invalid: false
        implicitHeight: 30
        padding: 8
        verticalAlignment: TextInput.AlignVCenter
        placeholderTextColor: tile.muted
        color: invalid ? tile.danger : tile.host.ink
        selectByMouse: true
        background: Rectangle {
            radius: 7
            color: Qt.alpha(tile.host.ink, field.activeFocus ? 0.07 : 0.045)
            border.color: field.invalid ? tile.danger : field.activeFocus ? tile.tone : "transparent"
        }
    }

    component TimeField: ReminderField {
        id: field
        invalid: !!text.trim() && tile.service?.parseTime(text) === null
        Layout.preferredWidth: 86
        leftPadding: 28
        placeholderText: Tr.t("Time")
        maximumLength: 5
        font.features: { "tnum": 1 }
        Accessible.name: Tr.t("Time, optional")
        LineIcon {
            x: 9
            anchors.verticalCenter: parent.verticalCenter
            width: 13
            height: 13
            name: "clock"
            color: field.invalid ? tile.danger : tile.muted
        }
    }

    DockPanel {
        id: panel
        tile: tile
        host: tile.host
        preferredWidth: 560
        fixedHeight: 610
        title: Tr.date(new Date((tile.service?.today ?? "") + "T12:00:00"), "dddd")
        subtitle: Tr.date(new Date((tile.service?.today ?? "") + "T12:00:00"), "d MMMM yyyy")
                  + (tile.pendingCount ? ", " + Tr.t("%1 to do").arg(tile.pendingCount) : "")
        leading: DayMark {
            width: 40
            height: 40
        }
        property string editing: ""
        property string view: "days"
        property string selectedDay: tile.service?.today ?? ""
        property bool confirmClear: false
        function selectDay(day) {
            selectedDay = day;
            editing = "";
            scroll.contentItem.contentY = 0;
        }
        function stepDay(offset) {
            const date = new Date(selectedDay + "T12:00:00");
            date.setDate(date.getDate() + offset);
            selectDay(tile.service.dayKey(date));
        }
        onDismissed: {
            confirmClear = false;
            editing = "";
            composer.text = "";
            composerTime.text = "";
        }
        onAcceptsKeyboardChanged: if (acceptsKeyboard && !editing)
            composer.forceActiveFocus()
        readonly property var groups: {
            const service = tile.service;
            if (!service || !visible)
                return [];
            const byDay = {};
            for (const item of service.items) {
                let day = item.day;
                if (view === "history") {
                    if (!item.done)
                        continue;
                    day = service.completionDay(item);
                } else if (view === "upcoming") {
                    if (item.done || day <= service.today)
                        continue;
                } else if (day !== selectedDay && !(selectedDay === service.today && day < selectedDay && !item.done)) {
                    continue;
                }
                (byDay[day] = byDay[day] || []).push(item);
            }
            const order = view === "history"
                ? (a, b) => (b.doneAt || 0) - (a.doneAt || 0)
                : (a, b) => Number(a.done) - Number(b.done) || (a.at || "99").localeCompare(b.at || "99") || a.created - b.created;
            return Object.keys(byDay).sort((a, b) => {
                if (a === selectedDay && view === "days") return -1;
                if (b === selectedDay && view === "days") return 1;
                return view === "upcoming" ? a.localeCompare(b) : b.localeCompare(a);
            }).map(day => ({
                day,
                items: byDay[day].sort(order),
                count: view === "history" ? byDay[day].length : byDay[day].filter(item => !item.done).length
            }));
        }
        readonly property int doneCount: tile.service?.items.filter(item => item.done).length ?? 0
        function addFromComposer() {
            if (tile.service?.add(composer.text, composerTime.text, selectedDay)) {
                composer.text = "";
                composerTime.text = "";
                composer.forceActiveFocus();
            }
        }

        SegmentedTabs {
            ink: tile.host.ink
            tone: tile.tone
            current: panel.view
            model: [
                {id: "days", label: Tr.t("Days")},
                {id: "upcoming", label: Tr.t("Upcoming")},
                {id: "history", label: Tr.t("History"), count: panel.doneCount}
            ]
            onPicked: id => {
                panel.view = id;
                panel.editing = "";
                panel.confirmClear = false;
                scroll.contentItem.contentY = 0;
            }
        }

        RowLayout {
            visible: panel.view === "days"
            Layout.fillWidth: true
            IconButton {
                ink: tile.host.ink
                glyph: "back"
                tip: Tr.t("Previous day")
                enabled: !!panel.selectedDay
                onClicked: panel.stepDay(-1)
            }
            Text {
                Layout.fillWidth: true
                text: panel.selectedDay ? tile.dayTitle(panel.selectedDay) + " · " + Tr.date(new Date(panel.selectedDay + "T12:00:00"), "d MMM") : ""
                color: tile.host.ink
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }
            IconButton {
                ink: tile.host.ink
                glyph: "chevron"
                tip: Tr.t("Next day")
                enabled: !!panel.selectedDay
                onClicked: panel.stepDay(1)
            }
            IconButton {
                ink: tile.host.ink
                tone: tile.tone
                glyph: "calendar"
                label: Tr.t("Today")
                enabled: !!tile.service && panel.selectedDay !== tile.service.today
                onClicked: panel.selectDay(tile.service.today)
            }
        }

        Rectangle {
            Layout.fillWidth: true
            visible: panel.view === "days"
            implicitHeight: composerRow.implicitHeight + 12
            radius: 10
            color: Qt.alpha(tile.host.ink, 0.045)
            border.color: composer.activeFocus || composerTime.activeFocus ? Qt.alpha(tile.tone, 0.7) : Qt.alpha(tile.host.ink, 0.12)
            RowLayout {
                id: composerRow
                anchors.fill: parent
                anchors.margins: 6
                spacing: 6
                TextField {
                    id: composer
                    Layout.fillWidth: true
                    placeholderText: Tr.t("Add a reminder")
                    placeholderTextColor: tile.muted
                    color: tile.host.ink
                    selectByMouse: true
                    maximumLength: 500
                    font.pixelSize: 14
                    Accessible.name: Tr.t("New reminder")
                    background: Item {}
                    onAccepted: panel.addFromComposer()
                    KeyNavigation.tab: composerTime
                }
                TimeField {
                    id: composerTime
                    onAccepted: panel.addFromComposer()
                }
                IconButton {
                    ink: tile.host.ink
                    tone: tile.tone
                    primary: true
                    enabled: !!tile.service?.loaded && !!composer.text.trim() && !composerTime.invalid
                    glyph: "plus"
                    label: Tr.t("Add")
                    onClicked: panel.addFromComposer()
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: (panel.view === "days" && composerTime.invalid) || !!tile.service?.error
            text: panel.view === "days" && composerTime.invalid ? Tr.t("Write the time as 15:30, 9h or 18.") : tile.service?.error ?? ""
            textFormat: Text.PlainText
            color: tile.danger
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }

        ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: 1
            contentHeight: list.implicitHeight
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                id: list
                width: scroll.availableWidth
                spacing: 14
                Text {
                    visible: !panel.groups.length
                    Layout.fillWidth: true
                    text: !tile.service?.loaded ? Tr.t("Loading reminders…") : panel.view === "history" ? Tr.t("No completed reminders yet")
                        : panel.view === "upcoming" ? Tr.t("No upcoming reminders") : Tr.t("No reminders for this day")
                    color: tile.muted
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                }
                Repeater {
                    model: panel.groups
                    delegate: ColumnLayout {
                        id: group
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 1
                        visible: modelData.items.length > 0
                        SectionLabel {
                            ink: tile.host.ink
                            Layout.leftMargin: 4
                            Layout.bottomMargin: 3
                            title: tile.dayTitle(group.modelData.day) + (panel.view === "days" && group.modelData.day !== panel.selectedDay ? " · " + Tr.t("Overdue") : "")
                            count: group.modelData.count
                            countColor: panel.view === "days" && group.modelData.day !== panel.selectedDay ? tile.danger : tile.tone
                        }
                        Repeater {
                            model: group.modelData.items
                            delegate: ReminderRow {
                                required property var modelData
                                item: modelData
                                editor: panel
                                earlier: item.day < tile.service.today
                            }
                        }
                    }
                }
            }
        }

        RowLayout {
            visible: panel.view === "history" && panel.doneCount > 0
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                visible: panel.confirmClear
                text: Tr.t("Delete all completed reminders?")
                color: tile.danger
                wrapMode: Text.WordWrap
            }
            IconButton {
                visible: panel.confirmClear
                ink: tile.host.ink
                glyph: "close"
                label: Tr.t("Cancel")
                onClicked: panel.confirmClear = false
            }
            IconButton {
                ink: tile.host.ink
                tone: tile.tone
                danger: true
                glyph: "trash"
                label: panel.confirmClear ? Tr.t("Delete history") : Tr.t("Clear history")
                onClicked: {
                    if (panel.confirmClear) {
                        tile.service.clearDone();
                        panel.confirmClear = false;
                    } else {
                        panel.confirmClear = true;
                    }
                }
            }
        }
    }

    component ReminderRow: Rectangle {
        id: row
        required property var item
        required property var editor
        property bool earlier: false
        readonly property bool editing: row.editor.editing === item.id
        readonly property bool overdue: tile.service.isOverdue(item)
        Layout.fillWidth: true
        implicitHeight: Math.max(36, (editing ? editRow.implicitHeight : textLine.implicitHeight) + 14)
        radius: 8
        color: editing ? Qt.alpha(tile.host.ink, 0.055) : hover.hovered ? Qt.alpha(tile.host.ink, 0.035) : "transparent"
        HoverHandler { id: hover }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            spacing: 10
            // Done toggle: a ring that fills in the reminder tone.
            ToolButton {
                id: check
                HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                Layout.alignment: row.editing ? Qt.AlignVCenter : Qt.AlignTop
                Layout.topMargin: row.editing ? 0 : 4
                implicitWidth: 26
                implicitHeight: 26
                focusPolicy: Qt.TabFocus
                Accessible.name: row.item.done ? Tr.t("Mark as not done") : Tr.t("Mark as done")
                onClicked: tile.service.toggle(row.item.id)
                contentItem: Item {
                    Rectangle {
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        radius: 9
                        color: row.item.done ? tile.tone : check.hovered ? Qt.alpha(tile.tone, 0.16) : "transparent"
                        border.width: row.item.done ? 0 : 1.5
                        border.color: row.overdue ? tile.danger : check.hovered ? tile.tone : Qt.alpha(tile.host.ink, 0.42)
                        LineIcon {
                            visible: row.item.done || check.hovered
                            anchors.centerIn: parent
                            width: 12
                            height: 12
                            name: "check"
                            stroke: 2
                            color: row.item.done ? tile.host.background : tile.tone
                        }
                    }
                }
                background: Rectangle {
                    radius: 13
                    color: "transparent"
                    border.width: check.visualFocus ? 1.5 : 0
                    border.color: tile.tone
                }
            }
            Text {
                id: textLine
                visible: !row.editing
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: row.item.text
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: row.item.done ? Qt.alpha(tile.host.ink, 0.42) : tile.host.ink
                font.pixelSize: 13
                font.strikeout: row.item.done
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        row.editor.editing = row.item.id;
                        editText.text = row.item.text;
                        editTime.text = row.item.at || "";
                        editDay.text = row.item.day;
                        editText.forceActiveFocus();
                        editText.selectAll();
                    }
                }
            }
            RowLayout {
                id: editRow
                visible: row.editing
                Layout.fillWidth: true
                spacing: 6
                ReminderField {
                    id: editText
                    Layout.fillWidth: true
                    maximumLength: 500
                    Accessible.name: Tr.t("Reminder text")
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
                    Keys.onEscapePressed: row.editor.editing = ""
                    onAccepted: if (tile.service.update(row.item.id, text, editTime.text, editDay.text)) row.editor.editing = ""
                }
                ReminderField {
                    id: editDay
                    invalid: !tile.service.validDay(text)
                    Layout.preferredWidth: 114
                    maximumLength: 10
                    placeholderText: "YYYY-MM-DD"
                    font.features: { "tnum": 1 }
                    Accessible.name: Tr.t("Scheduled date, YYYY-MM-DD")
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
                    Keys.onEscapePressed: row.editor.editing = ""
                    onAccepted: if (tile.service.update(row.item.id, editText.text, editTime.text, text)) row.editor.editing = ""
                }
                TimeField {
                    id: editTime
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
                    Keys.onEscapePressed: row.editor.editing = ""
                    onAccepted: if (tile.service.update(row.item.id, editText.text, text, editDay.text)) row.editor.editing = ""
                }
                IconButton {
                    Layout.preferredHeight: 30
                    ink: tile.host.ink
                    tone: tile.tone
                    primary: true
                    glyph: "check"
                    tip: Tr.t("Save")
                    enabled: !!editText.text.trim() && !editTime.invalid && !editDay.invalid
                    onClicked: if (tile.service.update(row.item.id, editText.text, editTime.text, editDay.text)) row.editor.editing = ""
                }
            }
            Rectangle {
                visible: !!row.item.at && !row.editing
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: timeText.implicitWidth + 12
                implicitHeight: 22
                radius: 6
                color: Qt.alpha(row.overdue ? tile.danger : tile.tone, row.item.done ? 0.06 : 0.14)
                Text {
                    id: timeText
                    anchors.centerIn: parent
                    text: row.item.at || ""
                    color: row.item.done ? Qt.alpha(tile.host.ink, 0.42) : row.overdue ? tile.danger : tile.tone
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                }
            }
            IconButton {
                visible: row.earlier && !row.item.done && !row.editing && hover.hovered
                ink: tile.host.ink
                tone: tile.tone
                glyph: "calendar"
                tip: Tr.t("Move to today")
                onClicked: tile.service.moveToToday(row.item.id)
            }
            IconButton {
                visible: hover.hovered && !row.editing
                ink: tile.host.ink
                tone: tile.tone
                danger: true
                glyph: "trash"
                tip: Tr.t("Delete")
                onClicked: tile.service.remove(row.item.id)
            }
        }
    }
}
