import QtQuick
import Quickshell
import Quickshell.Io
import "../../components"

// Reminders are kept in $XDG_STATE_HOME/orla/reminders.json.
// Each item: { id, text, day: "yyyy-MM-dd", at: "HH:mm" | "", done, created, doneAt, notified }
Item {
    id: service
    required property var host
    readonly property string directory: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/orla"
    property var items: []
    property bool loaded: false
    property string error: ""
    property string today: dayKey(new Date())
    property string clock: Qt.formatTime(new Date(), "HH:mm")
    readonly property var pending: items.filter(item => !item.done)
    readonly property int pendingCount: pending.length
    readonly property var overdue: pending.filter(item => isOverdue(item))
    readonly property var next: pending.filter(item => item.day === today && item.at && item.at >= clock)
                                      .sort((a, b) => a.at.localeCompare(b.at))[0] ?? null

    function dayKey(date) {
        return Qt.formatDate(date, "yyyy-MM-dd");
    }
    function completionDay(item) {
        return item.doneAt > 0 ? dayKey(new Date(item.doneAt)) || item.day : item.day;
    }
    function validDay(day) {
        return /^\d{4}-\d{2}-\d{2}$/.test(day) && dayKey(new Date(day + "T12:00:00")) === day;
    }
    function isOverdue(item) {
        return !item.done && (item.day < today || (item.day === today && !!item.at && item.at < clock));
    }
    // "15", "15:30", "15h", "15h30", "9.30" → "15:30"; "" for no time; null when it is not a time.
    function parseTime(value) {
        const text = String(value || "").trim().toLowerCase();
        if (!text)
            return "";
        const match = text.match(/^([01]?\d|2[0-3])(?:[:h.]([0-5]\d)?)?$/);
        if (!match)
            return null;
        return String(match[1]).padStart(2, "0") + ":" + (match[2] || "00");
    }
    function commit(next) {
        items = next;
        file.setText(JSON.stringify({version: 1, items: next}, null, 1) + "\n");
    }
    function add(text, time, day = today) {
        const clean = String(text || "").trim();
        const at = parseTime(time);
        if (!loaded || !clean || at === null || !validDay(day))
            return false;
        const now = new Date();
        commit([...items, {
            id: now.getTime().toString(36) + Math.random().toString(36).slice(2, 6),
            text: clean.slice(0, 500),
            day,
            at,
            done: false,
            created: now.getTime(),
            doneAt: 0,
            notified: !!at && day === today && at <= clock
        }]);
        return true;
    }
    function update(id, text, time, day) {
        const clean = String(text || "").trim();
        const at = parseTime(time);
        if (!clean || at === null || !validDay(day))
            return false;
        commit(items.map(item => item.id !== id ? item : Object.assign({}, item, {
            text: clean.slice(0, 500),
            day,
            at,
            notified: day === item.day && at === item.at ? item.notified : !!at && day === today && at <= clock
        })));
        return true;
    }
    function toggle(id) {
        commit(items.map(item => item.id !== id ? item : Object.assign({}, item, {
            done: !item.done,
            doneAt: item.done ? 0 : Date.now()
        })));
    }
    // Brings an unfinished reminder from an earlier day to today.
    function moveToToday(id) {
        commit(items.map(item => item.id !== id ? item : Object.assign({}, item, {day: today, at: "", notified: false})));
    }
    function remove(id) {
        commit(items.filter(item => item.id !== id));
    }
    function clearDone() {
        commit(items.filter(item => !item.done));
    }
    function read() {
        try {
            const text = file.text();
            const data = text.trim() ? JSON.parse(text) : {items: []};
            items = (Array.isArray(data.items) ? data.items : []).filter(item => item && item.id && item.text && item.day);
            error = "";
        } catch (e) {
            error = Tr.t("Could not read the reminders file: %1").arg(e.message);
        }
        loaded = true;
    }
    function notifyDue() {
        const due = items.filter(item => !item.done && !item.notified && item.day === today && item.at && item.at <= clock);
        if (!due.length)
            return;
        for (const item of due)
            Quickshell.execDetached(["notify-send", "--app-name=Orla", "--icon=appointment-soon", "--urgency=normal",
                                     Tr.t("Reminder") + " · " + item.at, item.text]);
        const ids = new Set(due.map(item => item.id));
        commit(items.map(item => ids.has(item.id) ? Object.assign({}, item, {notified: true}) : item));
    }

    Process {
        id: makeDirectory
        command: ["mkdir", "-p", service.directory]
        onExited: file.path = service.directory + "/reminders.json"
    }
    FileView {
        id: file
        atomicWrites: true
        watchChanges: true
        printErrors: false
        onLoaded: service.read()
        onLoadFailed: error => {
            // A missing file is an empty list; anything else is worth saying.
            if (error !== FileViewError.FileNotFound)
                service.error = Tr.t("Could not read the reminders file.");
            service.items = [];
            service.loaded = true;
        }
        onFileChanged: reload()
        onSaveFailed: () => service.error = Tr.t("Could not save reminders to %1.").arg(path)
        onSaved: service.error = ""
    }
    Timer {
        running: service.loaded
        repeat: true
        interval: 20000
        triggeredOnStart: true
        onTriggered: {
            const now = new Date();
            service.today = service.dayKey(now);
            service.clock = Qt.formatTime(now, "HH:mm");
            service.notifyDue();
        }
    }
    Component.onCompleted: makeDirectory.running = true
}
