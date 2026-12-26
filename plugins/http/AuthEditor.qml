import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// Authentication of a request, folder, environment or workspace. Edits level.auth in place.
ScrollView {
    id: editor
    required property var ui
    required property var service
    property var level: null
    property var names: []
    property bool root: false // a workspace has nothing to inherit from
    property string inheritedFrom: ""
    signal edited
    property int tick: 0
    readonly property var auth: { tick; return level?.auth ?? {type: "inherit"}; }
    contentWidth: availableWidth
    clip: true

    function set(key, value) {
        level.auth = Object.assign({}, level.auth, {[key]: value});
        edited();
    }
    function choose(type) {
        const old = level.auth;
        service.drop(old);
        const next = {type};
        if (type === "oauth2")
            Object.assign(next, {grant: "client_credentials", tokenRef: "@secret:" + Model.uid(32)});
        if (type === "headers")
            next.rows = [];
        // The user name and password carry over between the two password schemes.
        if (["basic", "digest"].includes(type) && ["basic", "digest"].includes(old?.type))
            Object.assign(next, {username: old.username ?? "", password: old.password ?? ""});
        level.auth = next;
        tick++;
        edited();
    }

    component Entry: Labeled {
        id: entry
        required property string key
        property string placeholder: ""
        ui: editor.ui
        Field {
            Layout.fillWidth: true
            ui: editor.ui
            names: editor.names
            name: entry.label
            code: !!text
            placeholderText: entry.placeholder
            text: editor.auth[entry.key] ?? ""
            onTextEdited: editor.set(entry.key, text)
        }
    }
    component Secret: Labeled {
        id: hidden
        required property string key
        ui: editor.ui
        SecretField {
            Layout.fillWidth: true
            ui: editor.ui
            service: editor.service
            names: editor.names
            name: hidden.label
            value: editor.auth[hidden.key] ?? ""
            onEdited: value => editor.set(hidden.key, value)
        }
    }

    ColumnLayout {
        width: editor.availableWidth
        spacing: 10
        Labeled {
            ui: editor.ui
            label: "Type"
            Picker {
                ui: editor.ui
                name: "Authentication type"
                implicitWidth: 220
                current: editor.auth.type
                options: (editor.root ? [] : [{id: "inherit", label: "Inherit"}]).concat([{id: "none", label: "None"}, {id: "bearer", label: "Bearer token", line: true}, {id: "basic", label: "Basic"}, {id: "digest", label: "Digest"},
                    {id: "apikey", label: "API key"}, {id: "oauth2", label: "OAuth 2.0"}, {id: "headers", label: "Custom headers"}, {id: "cookie", label: "Session cookie"}])
                onPicked: id => { if (id !== editor.auth.type) editor.choose(id); }
            }
            Item { Layout.fillWidth: true }
        }
        Text {
            visible: ["inherit", "none", "cookie"].includes(editor.auth.type)
            Layout.fillWidth: true
            text: editor.auth.type === "inherit" ? (editor.inheritedFrom ? "Uses the authentication set on " + editor.inheritedFrom + "." : "Nothing above sets authentication, so none is sent.")
                : editor.auth.type === "none" ? "Sends no authentication, even if a level above sets one." : "Cookies set by responses are kept and sent automatically. Use this to add one by hand."
            wrapMode: Text.WordWrap
            color: editor.ui.muted
            font.pixelSize: 12
        }
        Loader {
            Layout.fillWidth: true
            // Rebuilt with the type, so every field starts from the new values.
            sourceComponent: ({bearer: bearerPart, basic: passwordPart, digest: passwordPart, apikey: keyPart, oauth2: oauthPart, headers: headersPart, cookie: cookiePart})[editor.auth.type] ?? null
        }
    }
    Component {
        id: bearerPart
        ColumnLayout {
            spacing: 8
            Secret { label: "Token"; key: "token" }
            Entry { label: "Prefix"; key: "prefix"; placeholder: "Bearer" }
        }
    }
    Component {
        id: passwordPart
        ColumnLayout {
            spacing: 8
            Entry { label: "User name"; key: "username" }
            Secret { label: "Password"; key: "password" }
        }
    }
    Component {
        id: keyPart
        ColumnLayout {
            spacing: 8
            Entry { label: "Name"; key: "name"; placeholder: "X-API-Key" }
            Secret { label: "Value"; key: "value" }
            Labeled {
                ui: editor.ui
                label: "Send in"
                Picker {
                    id: where
                    ui: editor.ui
                    current: editor.auth.in ?? "header"
                    options: [{id: "header", label: "Header"}, {id: "query", label: "Query"}, {id: "cookie", label: "Cookie"}]
                    onPicked: id => { editor.set("in", id); current = id; }
                }
                Item { Layout.fillWidth: true }
            }
        }
    }
    Component {
        id: cookiePart
        ColumnLayout { Secret { label: "Cookie"; key: "value" } }
    }
    Component {
        id: headersPart
        Rows {
            ui: editor.ui
            service: editor.service
            names: editor.names
            implicitHeight: Math.max(120, Math.min(260, count * 32))
            readonly property int count: rows.length + 1
            rows: editor.auth.rows ?? []
            onEdited: editor.edited()
        }
    }
    Component {
        id: oauthPart
        ColumnLayout {
            id: oauth
            spacing: 8
            property string grant: editor.auth.grant ?? "client_credentials"
            Labeled {
                ui: editor.ui
                label: "Grant"
                Picker {
                    ui: editor.ui
                    implicitWidth: 220
                    current: oauth.grant
                    options: [{id: "client_credentials", label: "Client credentials"}, {id: "authorization_code", label: "Authorization code + PKCE"}, {id: "password", label: "Password"}]
                    onPicked: id => { editor.set("grant", id); oauth.grant = id; }
                }
                Item { Layout.fillWidth: true }
            }
            Entry { visible: oauth.grant === "authorization_code"; label: "Authorization URL"; key: "authUrl" }
            Entry { label: "Token URL"; key: "tokenUrl" }
            Entry { label: "Client ID"; key: "clientId" }
            Secret { label: "Client secret"; key: "clientSecret" }
            Entry { visible: oauth.grant === "password"; label: "User name"; key: "username" }
            Secret { visible: oauth.grant === "password"; label: "Password"; key: "password" }
            Entry { label: "Scope"; key: "scope" }
            Entry { label: "Audience"; key: "audience" }
            Entry {
                visible: oauth.grant === "authorization_code"
                label: "Redirect port"
                key: "redirectPort"
                placeholder: "Any free port"
                hint: "Register http://127.0.0.1:<port>/callback with the provider."
            }
            Labeled {
                ui: editor.ui
                label: "Client login in"
                Picker {
                    ui: editor.ui
                    current: editor.auth.clientAuth ?? "header"
                    options: [{id: "header", label: "Basic header"}, {id: "body", label: "Request body"}]
                    onPicked: id => { editor.set("clientAuth", id); current = id; }
                }
                Item { Layout.fillWidth: true }
                IconButton {
                    ink: editor.ui.ink
                    tone: editor.ui.tone
                    primary: true
                    glyph: "restart"
                    label: "Get a new token"
                    onClicked: editor.service.getToken(editor.level.type === "request" ? editor.level : null, editor.level)
                }
            }
            Text {
                Layout.fillWidth: true
                text: "Tokens are fetched when a request needs one, kept in the keyring and refreshed when they expire."
                wrapMode: Text.WordWrap
                color: editor.ui.faint
                font.pixelSize: 11
            }
        }
    }
}
