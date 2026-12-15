import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"

ToolButton {
    id: widget
    required property var host
    readonly property var service: host.service
    readonly property var tasks: service?.tasks ?? []
    readonly property bool keepOpen: panel.visible
    readonly property color muted: Qt.alpha(host.ink, 0.74)
    readonly property color overdueInk: host.background.hslLightness > 0.5 ? "#9f343a" : "#ff9ea5"
    readonly property var searchTerms: searchKey(searchField.text).split(/\s+/).filter(Boolean)
    readonly property var matchingTasks: !searchTerms.length ? tasks : tasks.filter(task => {
        const content = searchKey([task.name, task.description, task.list, task.status, task.reference, task.id].join(" "));
        return searchTerms.every(term => content.includes(term));
    })

    function searchKey(value) {
        return value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/#/g, "").trim();
    }

    function dueLabel(due) {
        if (due === null)
            return "Sem prazo";
        const date = new Date(due);
        const today = new Date();
        const tomorrow = new Date(today.getFullYear(), today.getMonth(), today.getDate() + 1);
        if (date.toDateString() === today.toDateString())
            return "Vence hoje";
        if (date.toDateString() === tomorrow.toDateString())
            return "Vence amanhã";
        const label = date.toLocaleDateString(Qt.locale("pt_BR"), date.getFullYear() === today.getFullYear() ? "d MMM" : "d MMM yyyy");
        return (date < new Date(today.getFullYear(), today.getMonth(), today.getDate()) ? "Venceu em " : "Prazo em ") + label;
    }
    readonly property var errors: ({
        setup: "Configure o workspace e o token pessoal do ClickUp para carregar seus cards.",
        token: "O token é inválido ou expirou. Configure um novo token.",
        access: "Sua conta não conseguiu acessar o workspace do ClickUp.",
        limit: "O ClickUp limitou as consultas. Tente atualizar em instantes.",
        network: "Não foi possível atualizar os cards. Tente novamente."
    })
    readonly property string count: service?.loaded ? (service.limited ? "≥" : "") + tasks.length : "—"
    implicitWidth: host.edge
    implicitHeight: host.edge
    Accessible.name: "ClickUp · " + count
    ToolTip.visible: hovered && !panel.visible
    ToolTip.delay: 450
    ToolTip.text: "ClickUp"
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    onClicked: {
        panel.visible = !panel.visible;
        if (panel.visible)
            service?.refresh();
    }

    contentItem: Item {
        Column {
            spacing: 0
            anchors.centerIn: parent
            LineIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.round(widget.host.edge * 0.36)
                height: width
                name: "chevron-down"
                rotation: 180
                color: widget.host.accent
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: widget.count
                textFormat: Text.PlainText
                color: widget.host.ink
                font.pixelSize: Math.round(widget.host.edge * 0.22)
                font.weight: Font.DemiBold
            }
        }
    }

    background: TileFace {
        ink: widget.host.ink
        surface: widget.host.background
        tone: widget.host.accent
        hovered: widget.hovered
        active: panel.visible
        focused: widget.visualFocus
        raised: widget.host.cfg.tileFill === "raised"
        vertical: widget.host.vertical
        leftEdge: widget.host.leftEdge
    }

    DockPanel {
        id: panel
        tile: widget
        host: widget.host
        title: "ClickUp"
        subtitle: widget.service?.busy ? "Atualizando…"
            : widget.searchTerms.length ? widget.matchingTasks.length + " de " + widget.count + " tarefas"
            : widget.service?.loaded ? widget.count + " tarefas abertas atribuídas a você" : ""
        preferredWidth: 510
        fixedHeight: widget.tasks.length ? Math.min(580, 138 + widget.tasks.length * 125) : 0
        onDismissed: searchField.clear()

        trailing: [
            IconButton {
                ink: widget.host.ink
                glyph: "restart"
                tip: "Atualizar tarefas"
                enabled: !!widget.service && !widget.service.busy
                onClicked: widget.service.refresh()
            },
            IconButton {
                ink: widget.host.ink
                glyph: "external"
                label: "Inbox"
                enabled: !!widget.service?.workspace
                onClicked: Qt.openUrlExternally("https://app.clickup.com/" + widget.service.workspace + "/inbox?tab=primary")
            }
        ]

        TextField {
            id: searchField
            Layout.fillWidth: true
            visible: widget.tasks.length > 0
            implicitHeight: 36
            leftPadding: 33
            rightPadding: clearSearch.visible ? 34 : 10
            maximumLength: 160
            selectByMouse: true
            placeholderText: "Pesquisar cards"
            placeholderTextColor: widget.muted
            color: widget.host.ink
            selectionColor: widget.host.accent
            selectedTextColor: widget.host.background
            Accessible.name: placeholderText
            onTextChanged: cardList.positionViewAtBeginning()
            background: Rectangle {
                radius: 8
                color: Qt.alpha(widget.host.ink, 0.045)
                border.color: searchField.activeFocus ? widget.host.accent : Qt.alpha(widget.host.ink, 0.16)
                LineIcon {
                    anchors.left: parent.left
                    anchors.leftMargin: 11
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: 14
                    name: "search"
                    color: widget.muted
                }
            }
            IconButton {
                id: clearSearch
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                visible: searchField.length > 0
                ink: widget.host.ink
                glyph: "close"
                tip: "Limpar pesquisa"
                onClicked: {
                    searchField.clear();
                    searchField.forceActiveFocus();
                }
            }
        }

        Text {
            Layout.fillWidth: true
            visible: !!text
            text: widget.errors[widget.service?.error] || (widget.service?.loaded && !widget.tasks.length ? "Nenhuma tarefa aberta atribuída a você." : "")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: widget.muted
            font.pixelSize: 13
        }

        ListView {
            id: cardList
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            visible: widget.tasks.length > 0
            clip: true
            spacing: 5
            model: widget.matchingTasks
            ScrollBar.vertical: ScrollBar {}
            Text {
                visible: widget.searchTerms.length > 0 && cardList.count === 0
                anchors.top: parent.top
                anchors.topMargin: 6
                anchors.left: parent.left
                text: "Nenhum card encontrado."
                textFormat: Text.PlainText
                color: widget.muted
                font.pixelSize: 13
            }

            delegate: ToolButton {
                id: row
                required property var modelData
                width: ListView.view.width
                readonly property string location: modelData.list
                    ? modelData.list + "  /  #" + modelData.reference : "#" + modelData.reference
                readonly property string deadline: widget.dueLabel(modelData.due)
                leftPadding: 12
                rightPadding: 14
                topPadding: 10
                bottomPadding: 12
                focusPolicy: Qt.TabFocus
                Accessible.name: modelData.name + ", " + location + ", " + modelData.status + ", " + deadline
                onClicked: Qt.openUrlExternally("https://app.clickup.com/t/" + modelData.id)
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: 7
                    color: Qt.alpha(widget.host.ink, row.hovered || row.visualFocus ? 0.085 : 0.025)
                    border.width: row.visualFocus ? 1 : 0
                    border.color: widget.host.accent
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.margins: 1
                        height: 1
                        color: Qt.alpha(widget.host.ink, 0.09)
                    }
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            text: row.location
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: widget.muted
                            font.pixelSize: 11
                        }
                        LineIcon {
                            Layout.preferredWidth: 13
                            Layout.preferredHeight: 13
                            name: "external"
                            color: row.hovered || row.visualFocus ? widget.host.accent : widget.muted
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: row.modelData.name
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: widget.host.ink
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !!text
                        text: row.modelData.description
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        color: widget.muted
                        font.pixelSize: 12
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 5
                        spacing: 12
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Rectangle {
                                Layout.preferredWidth: 6
                                Layout.preferredHeight: 6
                                radius: 3
                                color: widget.host.accent
                            }
                            Text {
                                Layout.fillWidth: true
                                text: row.modelData.status
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: widget.host.ink
                                font.pixelSize: 12
                            }
                        }
                        Text {
                            text: row.deadline
                            textFormat: Text.PlainText
                            color: text.startsWith("Venceu") ? widget.overdueInk : widget.muted
                            font.pixelSize: 12
                            font.weight: text.startsWith("Vence") ? Font.DemiBold : Font.Normal
                        }
                    }
                }
            }
        }
    }
}
