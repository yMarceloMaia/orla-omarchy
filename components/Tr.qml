pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons
import "Portuguese.js" as Portuguese

// What Orla says, in the language chosen for it: Omarchy's, unless its settings name another. The English text is the key,
// so anything without a translation shows in English.
QtObject {
    // Read here, not handed over by the dock: widgets reach this folder by another address and get a translator of their own.
    property string choice: "system"
    property FileView settings: FileView {
        path: Quickshell.env("HOME") + "/.config/orla/settings.json"
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try { choice = JSON.parse(text()).language || "system"; } catch (_) {}
        }
        Component.onCompleted: reload()
    }
    readonly property string language: choice === "system" ? Commons.I18n?.language ?? "en" : choice
    readonly property bool portuguese: /^pt\b/.test(language)
    // The names of days and months follow it only in Portuguese, and the system otherwise.
    readonly property var locale: portuguese ? Qt.locale("pt_BR") : Qt.locale()

    function t(text) { return portuguese ? Portuguese.strings[text] ?? text : text; }
    // With a number in it, which stands for %1.
    function n(count, one, many) { return t(count === 1 ? one : many).replace("%1", count); }
    function date(value, format) {
        if (!portuguese) return Qt.formatDateTime(value, format);
        const text = locale.toString(value, format.replace("d MMMM yyyy", "d 'de' MMMM 'de' yyyy").replace(/^MMMM yyyy/, "MMMM 'de' yyyy"));
        return text.charAt(0).toUpperCase() + text.slice(1);
    }
}
