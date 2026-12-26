import QtQuick
import QtQuick.Controls.Basic
import "../../components"
import "Model.js" as Model

// A credential. The document only ever receives a reference; a value that uses {{variables}} is not secret and stays as text.
Item {
    id: secret
    required property var ui
    required property var service
    property string value: ""
    property var names: []
    property string name: "Secret"
    property string placeholder: ""
    property bool bare: false
    property bool revealed: false
    signal edited(string value)
    readonly property bool saved: Model.isRef(value)
    implicitHeight: 30
    implicitWidth: 200
    property bool loading: false
    function reload() {
        loading = true;
        revealed = false;
        field.text = saved ? "" : value;
        loading = false;
    }
    onValueChanged: if (!field.activeFocus) reload()
    Component.onCompleted: reload()
    Field {
        id: field
        anchors.fill: parent
        rightPadding: 34
        ui: secret.ui
        names: secret.names
        name: secret.name
        bare: secret.bare
        code: !!text
        echoMode: secret.revealed || Model.hasTemplate(text) || !text ? TextInput.Normal : TextInput.Password
        placeholderText: secret.saved && !text ? "••••••••••" : secret.placeholder
        onTextEdited: {
            if (secret.loading)
                return;
            if (!text || /^\{\{[^}]*\}?\}?$/.test(text) || Model.hasTemplate(text) && /\}\}/.test(text)) {
                secret.service.drop(secret.value);
                secret.value = text;
            } else {
                secret.value = secret.service.secretText(secret.value, text);
            }
            secret.edited(secret.value);
        }
    }
    IconButton {
        anchors.right: parent.right
        anchors.rightMargin: 3
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 24
        implicitHeight: 24
        visible: secret.saved || !!field.text && !Model.hasTemplate(field.text)
        ink: secret.ui.ink
        glyph: secret.revealed ? "eye-off" : "eye"
        tip: secret.revealed ? "Hide" : "Show"
        onClicked: {
            if (secret.revealed) {
                secret.revealed = false;
                if (secret.saved)
                    field.text = secret.service.typedSecret(secret.value);
            } else if (secret.saved && !field.text) {
                secret.service.reveal(secret.value, text => {
                    field.text = text;
                    secret.revealed = true;
                });
            } else {
                secret.revealed = true;
            }
        }
    }
}
