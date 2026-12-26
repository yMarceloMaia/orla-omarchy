import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

// Transfer settings of any level. An empty value inherits from the level above.
ScrollView {
    id: editor
    required property var ui
    required property var service
    property var level: null
    property var names: []
    signal edited
    contentWidth: availableWidth
    clip: true
    readonly property var settings: level?.settings ?? {}

    function set(key, value) {
        const next = Object.assign({}, level.settings);
        if (value === "" || value === null || value === undefined || Number.isNaN(value))
            delete next[key];
        else
            next[key] = value;
        level.settings = next;
        edited();
    }
    component NumberRow: Labeled {
        id: number
        required property string key
        property real scale: 1
        property string fallback
        property string unit: ""
        ui: editor.ui
        Field {
            Layout.preferredWidth: 110
            ui: editor.ui
            name: number.label
            placeholderText: number.fallback
            validator: RegularExpressionValidator { regularExpression: /\d{0,7}(\.\d{1,3})?/ }
            text: editor.level?.settings?.[number.key] !== undefined ? editor.level.settings[number.key] / number.scale : ""
            onTextEdited: editor.set(number.key, text === "" ? "" : Math.round(Number(text) * number.scale))
        }
        Text { text: number.unit; color: editor.ui.muted; font.pixelSize: 12 }
        Item { Layout.fillWidth: true }
    }
    component ChoiceRow: Labeled {
        id: choice
        required property string key
        required property string fallback
        ui: editor.ui
        Picker {
            id: choicePicker
            ui: editor.ui
            implicitWidth: 170
            name: choice.label
            current: { const value = editor.level?.settings?.[choice.key]; return value === undefined ? "" : value ? "on" : "off"; }
            options: [{id: "", label: "Inherit (" + choice.fallback + ")", short: "Inherit"}, {id: "on", label: "On"}, {id: "off", label: "Off"}]
            onPicked: id => { editor.set(choice.key, id === "" ? "" : id === "on"); current = id; }
        }
        Item { Layout.fillWidth: true }
    }
    component PathRow: Labeled {
        id: path
        required property string key
        ui: editor.ui
        FileField {
            Layout.fillWidth: true
            ui: editor.ui
            service: editor.service
            names: editor.names
            value: editor.level?.settings?.[path.key] ?? ""
            onEdited: value => editor.set(path.key, value)
        }
    }
    component TextRow: Labeled {
        id: line
        required property string key
        property string placeholder
        ui: editor.ui
        Field {
            Layout.fillWidth: true
            ui: editor.ui
            names: editor.names
            name: line.label
            code: !!text
            placeholderText: line.placeholder
            text: editor.level?.settings?.[line.key] ?? ""
            onTextEdited: editor.set(line.key, text)
        }
    }
    ColumnLayout {
        width: editor.availableWidth
        spacing: 8
        NumberRow { label: "Timeout"; key: "timeout"; scale: 1000; fallback: "30"; unit: "seconds, 0 for none" }
        NumberRow { label: "Connect timeout"; key: "connectTimeout"; scale: 1000; fallback: "10"; unit: "seconds" }
        ChoiceRow { label: "Follow redirects"; key: "followRedirects"; fallback: "on" }
        NumberRow { label: "Redirect limit"; key: "maxRedirects"; fallback: "10" }
        ChoiceRow { label: "Cookie jar"; key: "cookies"; fallback: "on"; hint: "Keeps cookies from responses and sends them back, per workspace." }
        NumberRow { label: "Largest response"; key: "maxResponseMb"; fallback: "50"; unit: "MB, then the download stops" }
        TextRow { label: "Proxy"; key: "proxy"; placeholder: "http://127.0.0.1:8888 or socks5h://…" }
        TextRow { label: "Bypass proxy for"; key: "noProxy"; placeholder: "localhost,127.0.0.1" }
        ChoiceRow { label: "Verify TLS"; key: "verifyTls"; fallback: "on" }
        PathRow { label: "CA certificate"; key: "caFile" }
        PathRow { label: "Client certificate"; key: "certFile" }
        PathRow { label: "Client key"; key: "keyFile" }
        Labeled {
            ui: editor.ui
            label: "Key password"
            SecretField {
                Layout.fillWidth: true
                ui: editor.ui
                service: editor.service
                names: editor.names
                name: "Key password"
                value: editor.level?.settings?.keyPassword ?? ""
                onEdited: value => editor.set("keyPassword", value)
            }
        }
    }
}
