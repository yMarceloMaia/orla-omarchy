import QtQuick
import Quickshell
import Quickshell.Io
import "../../components"

// Quick notes are kept in $XDG_STATE_HOME/orla/notes.json.
// Each item: { id, text, pinned, created, updated, deleted }. A deleted note (deleted: time) sits in
// Recently Deleted for 30 days, then is removed for good.
Item {
    id: service
    required property var host
    readonly property string directory: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/orla"
    readonly property int maxLength: 10000
    readonly property int keepDays: 30
    property var items: []
    property bool loaded: false
    property string error: ""
    // Pinned first, then the most recently changed.
    readonly property var sorted: items.filter(item => !item.deleted)
        .sort((a, b) => Number(!!b.pinned) - Number(!!a.pinned) || b.updated - a.updated)
    readonly property var trash: items.filter(item => item.deleted).sort((a, b) => b.deleted - a.deleted)
    readonly property int count: sorted.length
    readonly property var latest: sorted[0] ?? null

    function commit(next) {
        items = next;
        file.setText(JSON.stringify({version: 1, items: next}, null, 1) + "\n");
    }
    function clean(text) {
        return String(text || "").slice(0, maxLength);
    }
    // Returns the new note's id, or "" when there is nothing to save.
    function add(text) {
        const body = clean(text);
        if (!loaded || !body.trim())
            return "";
        const now = Date.now();
        const id = now.toString(36) + Math.random().toString(36).slice(2, 6);
        commit([...items, {id, text: body, pinned: false, created: now, updated: now}]);
        return id;
    }
    // Saves as the note is typed; a note left empty is removed later by prune().
    function update(id, text) {
        const body = clean(text);
        if (items.some(item => item.id === id && item.text !== body))
            commit(items.map(item => item.id !== id ? item : Object.assign({}, item, {text: body, updated: Date.now()})));
    }
    function prune() {
        if (items.some(item => !item.text.trim()))
            commit(items.filter(item => item.text.trim()));
    }
    function find(id) {
        return items.find(item => item.id === id) ?? null;
    }
    function togglePin(id) {
        commit(items.map(item => item.id !== id ? item : Object.assign({}, item, {pinned: !item.pinned})));
    }
    // Moves a note to Recently Deleted.
    function remove(id) {
        commit(items.map(item => item.id !== id ? item : Object.assign({}, item, {deleted: Date.now()})));
    }
    function restore(id) {
        commit(items.map(item => item.id !== id ? item : Object.assign({}, item, {deleted: 0})));
    }
    function erase(id) {
        commit(items.filter(item => item.id !== id));
    }
    function emptyTrash() {
        commit(items.filter(item => !item.deleted));
    }
    function daysLeft(item) {
        return Math.max(0, keepDays - Math.floor((Date.now() - item.deleted) / 86400000));
    }
    function purge() {
        const cutoff = Date.now() - keepDays * 86400000;
        if (items.some(item => item.deleted && item.deleted < cutoff))
            commit(items.filter(item => !item.deleted || item.deleted >= cutoff));
    }
    function copy(id) {
        const item = items.find(item => item.id === id);
        if (item)
            Quickshell.execDetached(["wl-copy", "--", item.text]);
    }
    // The first line is the title, as in macOS Notes; the preview is the next line with text.
    function title(item) {
        return (item?.text ?? "").split("\n").find(line => line.trim())?.trim() ?? "";
    }
    function preview(item) {
        const lines = (item?.text ?? "").split("\n").map(line => line.trim()).filter(line => line);
        return lines[1] ?? "";
    }
    function read() {
        try {
            const text = file.text();
            const data = text.trim() ? JSON.parse(text) : {items: []};
            items = (Array.isArray(data.items) ? data.items : []).filter(item => item && item.id && typeof item.text === "string")
                .map(item => Object.assign({pinned: false, created: 0, updated: item.created || 0}, item));
            error = "";
        } catch (e) {
            error = Tr.t("Could not read the notes file: %1").arg(e.message);
        }
        loaded = true;
        purge();
    }

    Process {
        id: makeDirectory
        command: ["mkdir", "-p", service.directory]
        onExited: file.path = service.directory + "/notes.json"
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
                service.error = Tr.t("Could not read the notes file.");
            service.items = [];
            service.loaded = true;
        }
        onFileChanged: reload()
        onSaveFailed: () => service.error = Tr.t("Could not save notes to %1.").arg(path)
        onSaved: service.error = ""
    }
    Timer {
        running: service.loaded
        repeat: true
        interval: 3600000
        onTriggered: service.purge()
    }
    Component.onCompleted: makeDirectory.running = true
}
