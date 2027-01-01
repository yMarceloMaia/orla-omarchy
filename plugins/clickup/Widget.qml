import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Tasks.js" as Tasks

ToolButton {
    id: widget
    required property var host
    readonly property var service: host.service
    readonly property var tasks: service?.tasks ?? []
    readonly property var following: service?.following ?? []
    readonly property bool keepOpen: panel.visible
    readonly property color muted: Qt.alpha(host.ink, 0.74)
    readonly property color overdueInk: host.background.hslLightness > 0.5 ? "#9f343a" : "#ff9ea5"
    property string tab: "mine"
    property string grouping: "deadline"
    property string expandedId: ""
    property double now: Date.now()
    readonly property var sourceTasks: tab === "mine" ? tasks : following
    readonly property var searchTerms: searchKey(searchField.text).split(/\s+/).filter(Boolean)
    readonly property var matchingTasks: !searchTerms.length ? sourceTasks : sourceTasks.filter(task => {
        const content = searchKey([task.name, task.description, task.space, task.folder, task.list, task.status,
            task.reference, task.id, task.priority?.label ?? "", task.parentName, (task.tags || []).map(tag => tag.name).join(" ")].join(" "));
        return searchTerms.every(term => content.includes(term));
    })
    readonly property var arrangedTasks: Tasks.arrange(matchingTasks, grouping, now)
    readonly property int overdueCount: Tasks.overdueCount(tasks, now)

    function searchKey(value) {
        return value.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/#/g, "").trim();
    }

    function shortDate(time) {
        const date = new Date(time);
        return date.toLocaleDateString(Qt.locale("pt_BR"), date.getFullYear() === new Date(now).getFullYear() ? "d MMM" : "d MMM yyyy");
    }

    function dueLabel(due) {
        if (due === null)
            return "Sem prazo";
        const bucket = Tasks.deadlineBucket(due, now);
        if (bucket === 1)
            return "Vence hoje";
        if (bucket === 2 && Tasks.deadlineBucket(due, now + 24 * 3600 * 1000) === 1)
            return "Vence amanhã";
        return (bucket === 0 ? "Venceu em " : "Prazo em ") + shortDate(due);
    }

    readonly property var errors: ({
        setup: "Configure o workspace e o token pessoal do ClickUp para carregar seus cards.",
        token: "O token é inválido ou expirou. Configure um novo token.",
        access: "Sua conta não conseguiu acessar o workspace do ClickUp.",
        limit: "O ClickUp limitou as consultas. Tente atualizar em instantes.",
        network: "Não foi possível atualizar os cards. Tente novamente."
    })
    readonly property string count: service?.loaded ? (service.limited ? "≥" : "") + tasks.length : "—"
    readonly property string emptyText: tab === "mine" ? "Nenhuma tarefa aberta atribuída a você."
        : service?.followingBusy ? "Buscando tarefas que você criou ou observa…"
        : "Nenhuma tarefa criada ou observada por você mudou nos últimos 14 dias."
    implicitWidth: host.edge
    implicitHeight: host.edge
    // With small icons the overdue count sits right in the corner, clear of the other one.
    padding: host.edge < 36 ? 2 : 6
    Accessible.name: "ClickUp · " + count + (overdueCount ? ", " + overdueCount + " atrasadas" : "")
    ToolTip.visible: hovered && !panel.visible
    ToolTip.delay: 450
    ToolTip.text: overdueCount ? "ClickUp · " + overdueCount + (overdueCount === 1 ? " atrasada" : " atrasadas") : "ClickUp"
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    onClicked: {
        panel.visible = !panel.visible;
        if (panel.visible) {
            now = Date.now();
            service?.refresh();
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: true
        onTriggered: widget.now = Date.now()
    }

    contentItem: Item {
        Column {
            spacing: widget.host.edge < 30 ? -2 : 0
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
                font.pixelSize: Math.max(9, Math.round(widget.host.edge * 0.22))
                font.weight: Font.DemiBold
            }
        }
        Rectangle {
            visible: widget.overdueCount > 0
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: widget.host.edge < 36 ? -2 : Math.round(widget.host.edge * 0.08)
            width: Math.max(height, overdueBadge.implicitWidth + 4)
            height: Math.max(10, Math.round(widget.host.edge * 0.26))
            radius: height / 2
            color: widget.overdueInk
            Text {
                id: overdueBadge
                anchors.centerIn: parent
                text: widget.overdueCount
                textFormat: Text.PlainText
                color: widget.host.background
                font.pixelSize: Math.max(8, Math.round(widget.host.edge * 0.17))
                font.weight: Font.Bold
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
        topEdge: widget.host.topEdge === true
    }

    DockPanel {
        id: panel
        tile: widget
        host: widget.host
        title: "ClickUp"
        subtitle: widget.service?.busy || (widget.tab === "following" && widget.service?.followingBusy) ? "Atualizando…"
            : widget.searchTerms.length ? widget.matchingTasks.length + " de " + widget.sourceTasks.length + " tarefas"
            : !widget.service?.loaded ? ""
            : widget.overdueCount ? widget.count + " tarefas abertas · " + widget.overdueCount + (widget.overdueCount === 1 ? " atrasada" : " atrasadas")
            : widget.count + " tarefas abertas atribuídas a você"
        preferredWidth: 540
        fixedHeight: widget.service?.loaded && !widget.service.error ? Math.min(640, 196 + Math.max(1, widget.sourceTasks.length) * 132) : 0
        onDismissed: {
            searchField.clear();
            widget.expandedId = "";
        }

        trailing: [
            IconButton {
                ink: widget.host.ink
                glyph: "restart"
                tip: "Atualizar tarefas"
                enabled: !!widget.service && !widget.service.busy
                onClicked: {
                    widget.now = Date.now();
                    widget.service.refresh();
                }
            },
            IconButton {
                ink: widget.host.ink
                glyph: "external"
                label: "Inbox"
                enabled: !!widget.service?.workspace
                onClicked: Qt.openUrlExternally("https://app.clickup.com/" + widget.service.workspace + "/inbox?tab=primary")
            }
        ]

        RowLayout {
            Layout.fillWidth: true
            visible: !!widget.service?.loaded
            spacing: 8
            SegmentedTabs {
                ink: widget.host.ink
                tone: widget.host.accent
                current: widget.tab
                model: [
                    {id: "mine", label: "Minhas", count: widget.tasks.length},
                    {id: "following", label: "Acompanhando", count: widget.service?.followingBusy && !widget.following.length ? "…" : (widget.service?.followingLimited ? "≥" : "") + widget.following.length}
                ]
                onPicked: id => {
                    widget.tab = id;
                    widget.expandedId = "";
                    cardList.positionViewAtBeginning();
                }
            }
            Item { Layout.fillWidth: true }
            SegmentedTabs {
                ink: widget.host.ink
                tone: widget.host.accent
                current: widget.grouping
                model: [{id: "deadline", label: "Prazo"}, {id: "priority", label: "Prioridade"}, {id: "status", label: "Status"}]
                onPicked: id => {
                    widget.grouping = id;
                    cardList.positionViewAtBeginning();
                }
            }
        }

        TextField {
            id: searchField
            Layout.fillWidth: true
            visible: widget.sourceTasks.length > 0
            implicitHeight: 36
            leftPadding: 33
            rightPadding: clearSearch.visible ? 34 : 10
            maximumLength: 160
            selectByMouse: true
            placeholderText: "Pesquisar por nome, lista, tag, status ou prioridade"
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
            text: widget.errors[widget.service?.error] || (widget.service?.loaded && !widget.sourceTasks.length ? widget.emptyText : "")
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
            visible: widget.sourceTasks.length > 0
            clip: true
            spacing: 5
            model: widget.arrangedTasks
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

            delegate: ColumnLayout {
                id: entry
                required property var modelData
                required property int index
                readonly property bool firstInSection: index === 0 || widget.arrangedTasks[index - 1]?.section !== modelData.section
                readonly property int sectionSize: widget.arrangedTasks.filter(task => task.section === modelData.section).length
                width: ListView.view.width
                spacing: 5

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: entry.index === 0 ? 0 : 9
                    Layout.leftMargin: 2
                    visible: entry.firstInSection
                    spacing: 6
                    Text {
                        text: entry.modelData.section
                        textFormat: Text.PlainText
                        color: widget.grouping === "deadline" && entry.modelData.section === "Atrasadas" ? widget.overdueInk : widget.host.ink
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: 0.6
                    }
                    Text {
                        text: entry.sectionSize
                        textFormat: Text.PlainText
                        color: widget.muted
                        font.pixelSize: 12
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 1
                        color: Qt.alpha(widget.host.ink, 0.1)
                    }
                }

                TaskCard {
                    Layout.fillWidth: true
                    task: entry.modelData
                    view: widget
                }
            }
        }
    }

    component TaskCard: ToolButton {
        id: row
        required property var task
        required property var view
        readonly property bool expanded: view.expandedId === task.id
        readonly property var info: view.service?.details?.[task.id]
        readonly property string location: [task.space, task.folder, task.list].filter(Boolean).join("  /  ")
        readonly property string deadline: view.dueLabel(task.due)
        readonly property bool overdue: Tasks.deadlineBucket(task.due, view.now) === 0
        readonly property color statusColor: task.statusColor || view.host.accent

        function requestDetails() {
            if (expanded && !info)
                view.service?.loadDetails(task.id);
        }
        onExpandedChanged: requestDetails()
        onInfoChanged: requestDetails()

        leftPadding: 12
        rightPadding: 8
        topPadding: 8
        bottomPadding: 11
        focusPolicy: Qt.TabFocus
        Accessible.name: task.name + ", " + location + ", " + task.status + ", " + deadline
            + (task.priority ? ", prioridade " + task.priority.label : "")
        onClicked: view.expandedId = expanded ? "" : task.id
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 7
            color: Qt.alpha(row.view.host.ink, row.expanded ? 0.07 : row.hovered || row.visualFocus ? 0.085 : 0.025)
            border.width: row.visualFocus ? 1 : 0
            border.color: row.view.host.accent
            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.margins: 6
                width: 3
                radius: 1.5
                visible: !!row.task.priority && row.task.priority.level <= 2
                color: row.task.priority?.color || row.view.overdueInk
            }
        }
        contentItem: ColumnLayout {
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                LineIcon {
                    visible: !!row.task.priority
                    Layout.preferredWidth: 12
                    Layout.preferredHeight: 12
                    name: "flag"
                    color: row.task.priority?.color || row.view.muted
                }
                Text {
                    Layout.fillWidth: true
                    text: (row.location ? row.location + "  ·  " : "") + "#" + row.task.reference
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    color: row.view.muted
                    font.pixelSize: 11
                }
                Text {
                    visible: !!row.task.updated
                    text: row.task.updated ? Tasks.ago(row.task.updated, row.view.now) : ""
                    textFormat: Text.PlainText
                    color: Qt.alpha(row.view.host.ink, 0.5)
                    font.pixelSize: 11
                }
                IconButton {
                    implicitWidth: 24
                    implicitHeight: 22
                    ink: row.view.host.ink
                    glyph: "external"
                    tip: "Abrir no ClickUp"
                    onClicked: Qt.openUrlExternally("https://app.clickup.com/t/" + row.task.id)
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.rightMargin: 6
                text: row.task.name
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: row.view.host.ink
                font.pixelSize: 15
                font.weight: Font.DemiBold
            }
            Text {
                Layout.fillWidth: true
                visible: !!text
                text: [row.task.parent ? "↳ Subtarefa" + (row.task.parentName ? " de " + row.task.parentName : "") : "", row.task.reason || ""]
                    .filter(Boolean).join("  ·  ")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: row.view.muted
                font.pixelSize: 11
                font.italic: true
            }
            Text {
                Layout.fillWidth: true
                Layout.rightMargin: 6
                visible: !!text
                text: row.task.description
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: row.expanded ? 12 : 2
                elide: Text.ElideRight
                color: row.view.muted
                font.pixelSize: 12
            }
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: 2
                visible: (row.task.tags || []).length > 0
                spacing: 4
                Repeater {
                    model: row.task.tags || []
                    delegate: Rectangle {
                        required property var modelData
                        width: tagText.implicitWidth + 12
                        height: 18
                        radius: 9
                        color: Qt.alpha(modelData.color || row.view.host.ink, 0.2)
                        border.color: Qt.alpha(modelData.color || row.view.host.ink, 0.45)
                        Text {
                            id: tagText
                            anchors.centerIn: parent
                            text: parent.modelData.name
                            textFormat: Text.PlainText
                            color: row.view.host.ink
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 4
                Layout.rightMargin: 6
                spacing: 12
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle {
                        Layout.preferredWidth: 8
                        Layout.preferredHeight: 8
                        radius: 4
                        color: row.statusColor
                    }
                    Text {
                        Layout.fillWidth: true
                        text: row.task.status
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: row.view.host.ink
                        font.pixelSize: 12
                        font.capitalization: Font.Capitalize
                    }
                }
                Meta {
                    visible: !!row.task.checklist
                    glyph: "check"
                    text: row.task.checklist ? row.task.checklist.done + "/" + row.task.checklist.total : ""
                    tone: row.task.checklist && row.task.checklist.done === row.task.checklist.total ? row.view.host.accent : row.view.muted
                }
                Meta {
                    visible: !!row.task.estimate || !!row.task.spent
                    glyph: "clock"
                    text: row.task.estimate ? Tasks.duration(row.task.spent) + " / " + Tasks.duration(row.task.estimate) : Tasks.duration(row.task.spent)
                    tone: row.task.estimate && row.task.spent > row.task.estimate ? row.view.overdueInk : row.view.muted
                }
                Meta {
                    visible: !!row.task.start && row.task.start > row.view.now
                    glyph: "play"
                    text: row.task.start ? "Começa " + row.view.shortDate(row.task.start) : ""
                    tone: row.view.muted
                }
                Meta {
                    glyph: "calendar"
                    text: row.deadline
                    tone: row.overdue ? row.view.overdueInk : row.view.muted
                    strong: row.deadline.startsWith("Vence")
                }
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.topMargin: 2
                Layout.rightMargin: 6
                visible: !!row.task.estimate
                implicitHeight: 3
                radius: 1.5
                color: Qt.alpha(row.view.host.ink, 0.08)
                Rectangle {
                    height: parent.height
                    radius: parent.radius
                    width: parent.width * Math.min(1, (row.task.spent || 0) / Math.max(1, row.task.estimate || 1))
                    color: row.task.spent > row.task.estimate ? row.view.overdueInk : row.view.host.accent
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: 6
                Layout.rightMargin: 6
                visible: row.expanded
                spacing: 7
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Qt.alpha(row.view.host.ink, 0.1)
                }
                Text {
                    Layout.fillWidth: true
                    visible: !row.info || !!row.info.error
                    text: !row.info ? "Carregando detalhes…" : row.view.errors[row.info.error] || row.view.errors.network
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: row.view.muted
                    font.pixelSize: 12
                }
                Meta {
                    Layout.fillWidth: true
                    fill: true
                    visible: !!row.info?.statusSince
                    glyph: "clock"
                    text: row.info?.statusSince ? "Em “" + row.task.status + "” " + Tasks.ago(row.info.statusSince, row.view.now)
                        + " (desde " + row.view.shortDate(row.info.statusSince) + ")" : ""
                    tone: row.view.muted
                }
                Meta {
                    Layout.fillWidth: true
                    fill: true
                    visible: !!row.info && !row.info.error
                    glyph: "comment"
                    text: !row.info?.commentCount ? "Nenhum comentário"
                        : (row.info.moreComments ? "25+" : row.info.commentCount) + (row.info.commentCount === 1 ? " comentário" : " comentários")
                        + (row.info.commentCount > row.info.comments.length ? " · mostrando os " + row.info.comments.length + " mais recentes" : "")
                    tone: row.view.host.ink
                    strong: true
                }
                Repeater {
                    model: row.info?.comments ?? []
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.leftMargin: 20
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            text: parent.modelData.author + (parent.modelData.date ? "  ·  " + Tasks.ago(parent.modelData.date, row.view.now) : "")
                                + (parent.modelData.replies ? "  ·  " + parent.modelData.replies + (parent.modelData.replies === 1 ? " resposta" : " respostas") : "")
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: row.view.muted
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                        Text {
                            Layout.fillWidth: true
                            text: parent.modelData.text || "(sem texto)"
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 4
                            elide: Text.ElideRight
                            color: row.view.host.ink
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }

    component Meta: RowLayout {
        id: meta
        property string glyph
        property string text
        property color tone
        property bool strong: false
        property bool fill: false
        spacing: 4
        LineIcon {
            Layout.preferredWidth: 12
            Layout.preferredHeight: 12
            name: meta.glyph
            color: meta.tone
        }
        Text {
            Layout.fillWidth: meta.fill
            text: meta.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: meta.tone
            font.pixelSize: 12
            font.weight: meta.strong ? Font.DemiBold : Font.Normal
        }
    }
}
