import QtQuick

// Colors and type shared by the client's views, derived from the dock's theme.
QtObject {
    required property var host
    readonly property color ink: host.ink
    readonly property color background: host.background
    readonly property bool light: background.hslLightness > 0.5
    readonly property color tone: light ? "#0b7a88" : "#5cc8d7"
    readonly property color muted: Qt.alpha(ink, 0.66)
    readonly property color faint: Qt.alpha(ink, 0.42)
    readonly property color line: Qt.alpha(ink, 0.1)
    readonly property color field: Qt.alpha(ink, 0.055)
    readonly property color good: light ? "#23803f" : "#6fd08c"
    readonly property color warn: light ? "#9a6200" : "#f0b65c"
    readonly property color bad: light ? "#b8323c" : "#ff8f8f"
    readonly property color info: light ? "#2563c9" : "#7db4ff"
    readonly property color violet: light ? "#7340c4" : "#bfa0ff"
    readonly property string mono: "monospace"
    readonly property var code: ({key: String(info), string: String(good), number: String(warn), word: String(violet), variable: String(tone), comment: String(Qt.tint(background, Qt.alpha(ink, 0.5)))})

    function method(name, kind = "http") {
        if (kind === "graphql")
            return violet;
        if (kind === "ws" || kind === "sse")
            return tone;
        return ({GET: good, POST: warn, PUT: info, PATCH: violet, DELETE: bad})[name] ?? muted;
    }
    function status(code) {
        return code >= 500 || !code ? bad : code >= 400 ? warn : code >= 300 ? info : good;
    }
}
