pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic
import Quickshell.Io
import "../../components"

ColumnLayout {
    id: tools
    required property var tile
    readonly property var service: tile.service
    readonly property string account: JSON.stringify([tile.activity.login, service.excludedOrg])
    readonly property var pins: service.favorites
    readonly property var stats: tile.activity.stats || {}
    readonly property var repositories: {
        const all = [...pins]
        for (const group of ["authored", "reviews", "issues", "inbox"])
            for (const row of tile.activity[group]?.rows || [])
                if (!all.includes(row.repo)) all.push(row.repo)
        return all
    }
    property string page: ""
    property int selectedMonth: -1
    readonly property int monthIndex: selectedMonth >= 0 && selectedMonth < (stats.months?.length || 0)
        ? selectedMonth : -1
    readonly property bool annual: monthIndex < 0
    readonly property var typeCounts: (annual ? stats.types : monthDetail?.types) || {}
    readonly property int periodTotal: annual ? (tile.activity.total || 0) : stats.months[monthIndex]
    readonly property var monthDetail: stats.monthly?.[monthIndex]
    property bool hideOutdated: false
    onPageChanged: {
        if (page === "stats") { selectedMonth = -1; activityView.contentY = 0 }
        if (page === "pr") { threadQuery.clear(); hideOutdated = false }
    }
    property string repo: ""
    property string branch: ""
    property var target: ({})
    property var result: ({})
    property var cache: ({})
    property var request: ({})
    property string message: ""
    property string link: ""
    property string confirmOp: ""
    property string error: ""
    readonly property bool busy: worker.running
    readonly property bool editing: ["comment", "create"].includes(page)
    readonly property bool writing: ["read","done","comment","create","close","cancel","rerun"].includes(request.op)
    readonly property bool detail: ["issue", "notification", "pr", "create", "comment"].includes(page)
    readonly property bool choosing: page === "choose" || page === "repos"
    readonly property bool pinned: pins.includes(repo)
    readonly property color ink: tile.ink
    readonly property color accent: tile.accent
    readonly property color muted: tile.muted
    readonly property color red: tile.light ? "#ad3030" : "#ff9999"
    visible: !!page
    Layout.fillWidth: true
    Layout.fillHeight: true
    spacing: 9
    onAccountChanged: {
        cache = {}
        page = ""
        repo = ""
        target = {}
        result = {}
        message = link = error = ""
        if (body) body.clear()
        if (titleField) titleField.clear()
    }
    function show(view, item, selectedBranch) {
        if (busy) return
        if (item) {
            target = item
            repo = item.repo || ""
        }
        branch = selectedBranch || ""
        page = view
        message = link = error = confirmOp = ""
        result = {}
        body.clear()
        titleField.clear()
        if (choosing) find.clear()
        if (["local","repo","traffic","actions","jobs"].includes(view)) load(view)
        if (view === "comment") body.forceActiveFocus()
        if (view === "create") titleField.forceActiveFocus()
    }
    function back() {
        if (busy) return
        if (confirmOp) { confirmOp = ""; return }
        if (page === "jobs") show("actions", null, branch)
        else if (page === "comment") show("issue")
        else if (page === "traffic" || page === "create") show("repo")
        else if (["actions","repo"].includes(page)) show("repos")
        else show("")
    }
    function load(op, force) {
        if (busy || !tile.activity.login) return
        const id = ["jobs","rerun","cancel","read","done","close","comment"].includes(op) ? target.number || target.id : ""
        const key = JSON.stringify([account, op, repo, branch, id])
        request = {op, repo, id, branch, login:tile.activity.login, excluded:service.excludedOrg,
                   account, key, title:titleField.text, body:body.text}
        error = message = link = confirmOp = ""
        const saved = cache[key]
        if (!force && saved && Date.now() - saved.time < (op === "local" ? 15000 : 60000)) {
            result = saved
            return
        }
        worker.running = true
    }
    function receive(value) {
        if (account !== request.account) return
        if (value.error) { error = value.error; return }
        if (writing) {
            cache = {}
            message = value.message
            link = value.url || ""
            page = "receipt"
            body.clear()
            titleField.clear()
            service.refresh()
        } else {
            value.time = Date.now()
            result = value
            if (Object.keys(cache).length >= 40) cache = {}
            cache[request.key] = value
        }
    }
    Process {
        id: worker
        command: ["python3", decodeURIComponent(Qt.resolvedUrl("operations.py").toString().slice(7))]
        stdinEnabled: true
        onStarted: {
            write(JSON.stringify(tools.request) + "\n")
            tools.request.body = tools.request.title = ""
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try { tools.receive(JSON.parse(text)) }
                catch (_) { tools.error = "No response. Check GitHub before retrying." }
            }
        }
        onExited: code => { if (code !== 0) tools.error = "Request interrupted. Check GitHub before retrying." }
    }
    component Action: IconButton {
        ink: tools.ink
        tone: tools.accent
        enabled: !tools.busy
    }
    component Info: Text {
        color: tools.muted
        font.pixelSize: 12
        textFormat: Text.PlainText
        Layout.fillWidth: true
        elide: Text.ElideRight
    }
    component Field: TextField {
        Layout.fillWidth: true
        color: tools.ink
        placeholderTextColor: tools.muted
        selectByMouse: true
        background: Rectangle {
            color: Qt.alpha(tools.ink, 0.06)
            border.color: parent.activeFocus ? tools.accent : Qt.alpha(tools.ink, 0.15)
            radius: 7
        }
    }
    component Card: Rectangle {
        Layout.fillWidth: true
        radius: 8
        color: Qt.alpha(tools.ink, 0.055)
    }
    RowLayout {
        Layout.fillWidth: true
        Action { glyph: "back"; tip: "Back"; onClicked: tools.back() }
        Info {
            text: ({pushes:"Start a pull request",choose:"New issue · Choose a repository",repos:"Repositories",local:"Local projects",stats:"Activity · UTC",actions:"Actions",jobs:"Jobs",repo:"Repository",traffic:"Traffic · 14 days",create:"New issue",comment:"Add comment",receipt:"GitHub",pr:"Pull request",issue:"Issue",notification:"Notification"})[tools.page] || ""
            font.pixelSize: 15
            font.weight: Font.DemiBold
            color: tools.ink
        }
        Action {
            visible: ["repo","actions","local","traffic","jobs"].includes(tools.page)
            glyph: "restart"; tip: "Refresh"; onClicked: tools.load(tools.page, true)
        }
        Action {
            visible: !!tools.repo && !tools.choosing && !["local","stats","receipt"].includes(tools.page)
            glyph: tools.pinned ? "pinned" : "pin"
            label: tools.pinned ? "Unpin" : "Pin"
            onClicked: tools.service.togglePin(tools.repo)
        }
    }
    SegmentedTabs {
        visible: ["repos","local","stats"].includes(tools.page)
        enabled: !tools.busy
        ink: tools.ink; tone: tools.accent
        current: tools.page
        model: [{id:"repos",label:"Repositories"},{id:"local",label:"Local"},{id:"stats",label:"Activity"}]
        onPicked: id => tools.show(id)
    }
    Info {
        visible: !!tools.repo && !tools.choosing && !["local","stats","receipt","pr"].includes(tools.page)
        text: tools.repo + (tools.branch ? "  /  " + tools.branch : "") + (tools.detail && tools.target.number ? "  #" + tools.target.number : "")
        color: tools.accent
    }
    Info {
        visible: tools.busy || !!tools.error
        text: tools.busy ? "Working…" : tools.error
        color: tools.error ? tools.red : tools.muted
        wrapMode: Text.Wrap
        maximumLineCount: 3
    }
    RowLayout {
        visible: tools.choosing
        Field {
            id: find
            placeholderText: "Filter or enter owner/repository"
            onAccepted: if (openRepo.enabled) openRepo.clicked()
        }
        Action {
            id: openRepo
            enabled: !tools.busy && /^[a-zA-Z0-9][a-zA-Z0-9-]*\/[a-zA-Z0-9_.-]+$/.test(find.text.trim())
                && ![".", ".."].includes(find.text.trim().split("/")[1])
                && find.text.trim().split("/")[0].toLowerCase() !== tools.service.excludedOrg.toLowerCase()
            glyph: "chevron"; label: "Open"
            onClicked: tools.show(tools.page === "choose" ? "create" : "repo", {repo:find.text.trim()})
        }
    }
    ListView {
        id: records
        visible: tools.choosing || ["actions","jobs","local"].includes(tools.page)
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 5
        model: tools.choosing ? tools.repositories.filter(name => name.toLowerCase().includes(find.text.trim().toLowerCase())).map(repo => ({repo}))
            : tools.result.rows || []
        onModelChanged: positionViewAtBeginning()
        ScrollBar.vertical: ScrollBar {}
        delegate: Rectangle {
            id: record
            required property var modelData
            readonly property var item: modelData
            readonly property bool local: tools.page === "local"
            readonly property bool run: tools.page === "actions"
            readonly property bool pinned: tools.pins.includes(item.repo)
            readonly property var pr: local ? (tools.tile.activity.authored?.rows || []).find(p =>
                p.headRepo?.toLowerCase() === item.repo?.toLowerCase() && p.head === item.branch) : null
            width: records.width
            implicitHeight: lines.implicitHeight + 14
            color: Qt.alpha(tools.ink, 0.045)
            radius: 8
            ColumnLayout {
                id: lines
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left; anchors.right: parent.right; anchors.margins: 9
                spacing: 2
                RowLayout {
                    Info { text: record.item.title || record.item.repo || ""; font.weight: Font.DemiBold; color: tools.ink; font.pixelSize: 13 }
                    Action {
                        visible: tools.page === "repos"
                        glyph: record.pinned ? "pinned" : "pin"
                        tip: record.pinned ? "Unpin" : "Pin"
                        primary: record.pinned
                        onClicked: tools.service.togglePin(record.item.repo)
                    }
                    Action { visible: tools.page === "repos" || record.local; glyph:"play"; label:"Actions"; onClicked: tools.show("actions", record.item, record.local ? record.item.branch : "") }
                    Action { visible: tools.choosing; glyph:"chevron"; label: tools.page === "choose" ? "New issue" : ""; tip:"Repository details"; onClicked: tools.show(tools.page === "choose" ? "create" : "repo", record.item) }
                    Action { visible: !!record.item.url; glyph:"external"; tip: tools.page === "jobs" ? "Open job logs" : "Open on GitHub"; onClicked: Qt.openUrlExternally(record.item.url) }
                }
                Info {
                    visible: record.local
                    text: (record.item.repo || "") + "  ·  " + (record.item.branch || "")
                }
                RowLayout {
                    visible: record.local
                    Info {
                        text: (record.item.changed || 0) + " changed  ·  " + (record.item.tracking ? "↑" + record.item.tracking.split(" ")[0].slice(1) + "  ↓" + record.item.tracking.split(" ")[1].slice(1) : "No upstream")
                    }
                    Action {
                        visible: record.item.branch !== "(detached)"
                        glyph:"external"
                        label: record.pr ? "#" + record.pr.number + " · " + record.pr.checks : "Compare"
                        onClicked: Qt.openUrlExternally(record.pr?.url || record.item.url + "/compare/" + encodeURIComponent(record.item.branch) + "?expand=1")
                    }
                }
                Info {
                    visible: record.run
                    text: [record.item.branch, record.item.updated ? Qt.formatDateTime(new Date(record.item.updated),"MMM d  HH:mm") : "",record.item.duration].filter(Boolean).join("  ·  ")
                }
                RowLayout {
                    visible: record.run || tools.page === "jobs"
                    Info {
                        text: (record.item.status || "").replace(/_/g, " ")
                        color: ["failure","timed_out"].includes(record.item.status) ? tools.red : record.item.status === "success" ? tools.tile.tone : tools.accent
                    }
                    Action { visible: record.run; glyph:"logs"; label:"Jobs"; onClicked: tools.show("jobs", Object.assign({},record.item,{repo:tools.repo}),tools.branch) }
                    Action {
                        visible: record.run && ["failure","timed_out","in_progress","queued","waiting"].includes(record.item.status)
                        readonly property bool failed: ["failure","timed_out"].includes(record.item.status)
                        glyph: failed ? "restart" : "stop"
                        label: failed ? "Rerun failed" : "Cancel"
                        onClicked: {
                            tools.target = Object.assign({}, record.item, {repo:tools.repo})
                            tools.confirmOp = failed ? "rerun" : "cancel"
                        }
                    }
                }
            }
        }
        Info {
            anchors.centerIn: parent
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: !records.count && !tools.busy && !tools.error
            text: tools.page === "local" ? "No registered GitHub projects." : tools.choosing ? "Enter owner/repository above." : "No recent runs or jobs."
        }
    }
    Flickable {
        id: activityView
        visible: tools.page === "stats"
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: width
        contentHeight: report.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        ColumnLayout {
            id: report
            width: activityView.width - 8
            spacing: 9
            RowLayout {
                Repeater {
                    model: [["Today",tools.stats.today],["Last 7 days",tools.stats.week],["This month",tools.stats.month]]
                    Card {
                        id: stat
                        required property var modelData
                        Layout.preferredWidth: 1
                        implicitHeight: 58
                        Column {
                            anchors.centerIn: parent
                            Text { text: stat.modelData[1] ?? "–"; font.pixelSize: 23; font.bold: true; color: tools.ink }
                            Text { text: stat.modelData[0]; color: tools.muted; font.pixelSize: 12 }
                        }
                    }
                }
            }
            Info {
                visible: tools.stats.previousWeek != null
                readonly property int delta: (tools.stats.week || 0) - (tools.stats.previousWeek || 0)
                text: delta === 0 ? "Same as the previous 7 days" : Math.abs(delta) + (delta > 0 ? " more" : " fewer") + " than the previous 7 days"
                color: delta > 0 ? tools.tile.tone : tools.muted
            }
            RowLayout {
                Info { text: "Monthly contributions"; color: tools.ink; font.weight: Font.DemiBold }
                Action {
                    glyph: "calendar"
                    label: "Full year"
                    primary: tools.annual
                    onClicked: tools.selectedMonth = -1
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Repeater {
                    model: tools.stats.months || []
                    ToolButton {
                        id: month
                        required property int modelData
                        required property int index
                        readonly property bool selected: month.index === tools.monthIndex
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 82
                        padding: 2
                        hoverEnabled: true
                        Accessible.name: Qt.locale().monthName(index) + ", " + modelData + " contributions"
                        Accessible.selected: selected
                        onClicked: tools.selectedMonth = index
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        ToolTip.visible: hovered
                        ToolTip.text: Accessible.name
                        background: Rectangle {
                            color: Qt.alpha(tools.ink, month.hovered ? 0.07 : 0)
                            radius: 4
                            border.width: month.visualFocus ? 1 : 0
                            border.color: tools.accent
                        }
                        contentItem: Item {
                            Rectangle {
                                anchors.bottom: caption.top
                                anchors.bottomMargin: 5
                                width: parent.width
                                height: Math.max(2, (parent.height - caption.height - 5) * month.modelData / Math.max(1, ...tools.stats.months))
                                color: Qt.alpha(tools.accent, month.selected ? 1 : month.hovered || tools.annual ? 0.72 : 0.45)
                                radius: 3
                            }
                            Text {
                                id: caption
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: Qt.locale().monthName(month.index, Locale.ShortFormat)
                                color: month.selected ? tools.ink : tools.muted
                                font.bold: month.selected
                                font.pixelSize: 10
                            }
                        }
                    }
                }
            }
            Info {
                text: tools.annual ? "Select a month to filter the breakdown below." : !tools.monthDetail?.active ? "No contributions this month."
                    : tools.monthDetail.active + (tools.monthDetail.active === 1 ? " active day" : " active days")
                        + "   ·   Best day  " + Qt.locale().monthName(tools.monthIndex, Locale.ShortFormat)
                        + " " + tools.monthDetail.day + "  (" + tools.monthDetail.peak + ")"
            }
            RowLayout {
                Info { text: !tools.annual && !tools.monthDetail?.types ? "Breakdown unavailable" : "Contributions by type"; color: tools.ink; font.weight: Font.DemiBold }
                Info {
                    text: (tools.annual ? "Year to date" : Qt.locale().monthName(tools.monthIndex)) + "   " + tools.periodTotal
                    horizontalAlignment: Text.AlignRight
                    color: tools.ink
                    font.bold: true
                }
            }
            Repeater {
                model: !tools.annual && !tools.monthDetail?.types ? [] : [["Commits","Commit"],["Pull requests","PullRequest"],["PR reviews","PullRequestReview"],["Issues","Issue"],
                        ["Repos created","Repository"],["Restricted","Restricted"]]
                        .concat(tools.typeCounts.Other ? [["Other","Other"]] : [])
                RowLayout {
                    id: metric
                    required property var modelData
                    readonly property int amount: tools.typeCounts[modelData[1]] || 0
                    Info { text: metric.modelData[0]; Layout.fillWidth: false; Layout.preferredWidth: 100 }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 6
                        radius: 3
                        color: Qt.alpha(tools.ink,0.08)
                        Rectangle {
                            height: parent.height
                            width: parent.width * Math.min(1, metric.amount / Math.max(1, tools.periodTotal))
                            radius: 3
                            color: tools.accent
                        }
                    }
                    Info { text: metric.amount; color: tools.ink; Layout.fillWidth: false; Layout.preferredWidth: 50; horizontalAlignment: Text.AlignRight }
                }
            }
            Info {
                visible: !!tools.typeCounts.Restricted
                text: "GitHub includes restricted contributions without disclosing their type."
                wrapMode: Text.Wrap
                maximumLineCount: 2
                font.pixelSize: 11
            }
            Info { text: "Year to date"; color: tools.ink; font.weight: Font.DemiBold }
            GridLayout {
                columns: 2
                Layout.fillWidth: true
                columnSpacing: 14
                rowSpacing: 6
                Info { text: "Active days  " + (tools.stats.activeDays || 0) }
                Info { text: "Daily average  " + (tools.stats.average || 0) }
                Info { text: "Current streak  " + (tools.stats.streak || 0) + " days" }
                Info { text: "Best streak  " + (tools.stats.longest || 0) + " days" }
            }
            Info {
                visible: !!tools.stats.bestDate
                text: "Busiest day  " + tools.stats.bestDate + "   ·   " + tools.stats.bestCount + " contributions"
            }
        }
    }
    ColumnLayout {
        visible: tools.page === "repo"
        Layout.fillWidth: true
        spacing: 10
        Info {
            visible: !!tools.result.url
            text: tools.result.stars + " stars    ·    " + tools.result.forks + " forks    ·    " + tools.result.open + " open issues and PRs"
            color: tools.ink
            font.pixelSize: 14
        }
        Info { visible: !!tools.result.pushed; text: (tools.result.branch || "") + "   ·   Last push  " + (tools.result.pushed ? Qt.formatDateTime(new Date(tools.result.pushed), "MMM d, yyyy  HH:mm") : "") }
        Action { visible: !!tools.result.release; glyph:"external"; label:"Release  " + (tools.result.release || "").slice(0,36); onClicked: Qt.openUrlExternally(tools.result.releaseUrl) }
        RowLayout {
            Action { glyph:"play"; label:"Actions"; onClicked: tools.show("actions") }
            Action { glyph:"health"; label:"Traffic"; onClicked: tools.show("traffic") }
            Action { glyph:"plus"; label:"New issue"; onClicked: tools.show("create") }
            Action { glyph:"external"; tip:"Open repository"; visible: !!tools.result.url; onClicked: Qt.openUrlExternally(tools.result.url) }
        }
    }
    Info {
        visible: tools.page === "traffic" && tools.result.views != null
        text: tools.result.views + " views    ·    " + tools.result.clones + " clones"
        font.pixelSize: 17
        color: tools.ink
    }
    Info {
        visible: tools.detail && tools.page !== "create" && tools.page !== "pr"
        text: tools.target.title || ""
        color: tools.ink
        font.pixelSize: 15
        font.weight: Font.DemiBold
        wrapMode: Text.Wrap
        maximumLineCount: 3
    }
    PullRequestSummary {
        visible: tools.page === "pr"
        Layout.fillWidth: true
        expanded: true
        pr: tools.target
        paletteSource: tools.tile
    }
    RowLayout {
        visible: tools.page === "pr"
        Layout.topMargin: 8
        Info {
            text: tools.target.moreThreads ? "Unresolved in first 50 conversations" : "Unresolved conversations"
            color: tools.ink
            font.weight: Font.DemiBold
            font.pixelSize: 13
        }
        Info {
            Layout.fillWidth: false
            text: (threadQuery.text.trim() || tools.hideOutdated) ? threads.count + " of " + (tools.target.unresolved || 0) : tools.target.unresolved || 0
            color: tools.target.unresolved ? tools.accent : tools.muted
            font.bold: true
        }
    }
    RowLayout {
        visible: tools.page === "pr" && (tools.target.threads?.length || 0) > 1
        Field {
            id: threadQuery
            placeholderText: "Filter by file, author or comment"
        }
        Action {
            visible: (tools.target.threads || []).some(t => t.outdated)
            glyph: tools.hideOutdated ? "check" : "sliders"
            primary: tools.hideOutdated
            label: tools.hideOutdated ? "Show outdated" : "Hide outdated"
            onClicked: tools.hideOutdated = !tools.hideOutdated
        }
    }
    Info {
        visible: tools.page === "pushes"
        text: "Recently pushed branches without an open PR. Review the changes on GitHub before submitting."
        wrapMode: Text.Wrap
        maximumLineCount: 3
    }
    ListView {
        id: threads
        readonly property bool pushes: tools.page === "pushes"
        visible: tools.page === "pr" || pushes
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 8
        model: {
            if (pushes) return tools.tile.pushSuggestions
            if (tools.page !== "pr") return []
            const query = threadQuery.text.trim().toLowerCase()
            return (tools.target.threads || []).filter(t => !(tools.hideOutdated && t.outdated)
                && [t.path, "@" + (t.author || ""), t.preview].join(" ").toLowerCase().includes(query))
        }
        onModelChanged: positionViewAtBeginning()
        ScrollBar.vertical: ScrollBar {}
        Info {
            anchors.centerIn: parent
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: threads.count === 0
            text: threads.pushes ? "No branches waiting for a PR." : tools.target.threads?.length ? "No matching conversations." : tools.target.unresolved || tools.target.moreThreads
                ? "Open the PR on GitHub to check all conversations." : "No conversations left to resolve."
        }
        delegate: ToolButton {
            id: discussion
            required property var modelData
            readonly property bool isBranch: !!item.branch
            readonly property var item: modelData
            width: threads.width - 7
            padding: 12
            hoverEnabled: true
            Accessible.name: discussion.isBranch ? "Compare " + item.branch : "Open discussion in " + item.path
            onClicked: Qt.openUrlExternally(item.url)
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: 8
                color: Qt.alpha(tools.ink, discussion.hovered ? 0.09 : 0.045)
                border.color: discussion.visualFocus ? tools.accent : "transparent"
            }
            contentItem: ColumnLayout {
                spacing: 6
                RowLayout {
                    Info {
                        text: discussion.isBranch ? discussion.item.branch : (discussion.item.path || "") + (discussion.item.line ? ":" + discussion.item.line : "")
                        color: tools.ink
                        elide: Text.ElideMiddle
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    Info {
                        Layout.fillWidth: false
                        text: discussion.isBranch ? "Compare & create" : "View thread"
                        color: Qt.tint(tools.accent, Qt.alpha(tools.ink, 0.25))
                    }
                    LineIcon { name: "external"; color: Qt.tint(tools.accent, Qt.alpha(tools.ink, 0.25)); implicitWidth: 13; implicitHeight: 13 }
                }
                Info {
                    visible: !discussion.isBranch && !!discussion.item.preview
                    text: discussion.item.preview || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    color: Qt.alpha(tools.ink, 0.86)
                }
                Info {
                    text: discussion.isBranch ? discussion.item.repo : [
                        discussion.item.author ? "@" + discussion.item.author : "Deleted user",
                        discussion.item.replies ? discussion.item.replies + (discussion.item.replies === 1 ? " reply" : " replies") : "",
                        discussion.item.outdated ? "Outdated" : ""
                    ].filter(Boolean).join("   ·   ")
                    font.pixelSize: 11
                }
            }
        }
    }
    TextEdit { id: clipboard; visible: false }
    function copy(value) {
        clipboard.text = value
        clipboard.selectAll()
        clipboard.copy()
        message = "Copied"
    }
    Field { id:titleField; visible: tools.page === "create"; placeholderText:"Issue title"; maximumLength: 256 }
    ScrollView {
        visible: tools.editing
        Layout.fillWidth: true; Layout.fillHeight: true
        TextArea {
            id: body
            color: tools.ink
            enabled: !tools.busy
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.Wrap
            placeholderText: tools.page === "comment" ? "Write a comment…" : "Description (optional)"
            placeholderTextColor: tools.muted
            background: Rectangle { color: Qt.alpha(tools.ink, 0.055); radius: 7 }
        }
    }
    Action {
        visible: tools.editing
        primary: true
        Layout.alignment: Qt.AlignRight
        enabled: !tools.busy && !!(tools.page === "create" ? titleField.text : body.text).trim()
        glyph:"check"
        label: tools.page === "create" ? "Create issue" : "Post comment"
        onClicked: tools.load(tools.page)
    }
    Info { visible: !!tools.message; text: tools.message; color: tools.tile.tone; font.pixelSize: 15 }
    Action { visible: !!tools.link; glyph:"external"; label:"View on GitHub"; onClicked: Qt.openUrlExternally(tools.link) }
    Item { visible: !records.visible && !threads.visible && !activityView.visible && !tools.editing; Layout.fillHeight: true }
    RowLayout {
        visible: tools.detail && !tools.editing
        Action { visible: tools.page === "notification"; glyph:"check"; label:"Mark read"; onClicked: tools.load("read") }
        Action { visible: tools.page === "notification"; glyph:"check"; label:"Done"; onClicked: tools.confirmOp = "done" }
        Action { visible: tools.page === "issue"; glyph:"edit"; label:"Comment"; onClicked: tools.show("comment") }
        Action { visible: tools.page === "issue"; glyph:"close"; label:"Close issue"; onClicked: tools.confirmOp = "close" }
        Action { visible: tools.page === "pr"; glyph:"copy"; label:"Branch"; onClicked: tools.copy(tools.target.head) }
        Action { visible: tools.page === "pr"; glyph:"play"; label:"Actions"; onClicked: tools.show("actions",null,tools.target.head) }
        Action { glyph:"copy"; label:"URL"; onClicked: tools.copy(tools.target.url) }
        Action { glyph:"external"; tip:"Open on GitHub"; onClicked: Qt.openUrlExternally(tools.target.url) }
    }
    Info {
        visible: !!tools.result.time && !tools.confirmOp
        text: "Updated " + Qt.formatTime(new Date(tools.result.time || 0), "HH:mm:ss") + (tools.page === "local" ? " · Local tracking refs" : "")
        font.pixelSize: 11
    }
    ColumnLayout {
        visible: !!tools.confirmOp
        Layout.fillWidth: true
        Info {
            color: tools.ink
            text: ({done:"Mark notification as done", close:"Close issue", cancel:"Cancel run", rerun:"Rerun failed jobs"})[tools.confirmOp] + " · " + (tools.target.title || "") + "?"
            wrapMode: Text.Wrap
            maximumLineCount: 2
        }
        RowLayout {
            Action { glyph:"back"; label:"Go back"; onClicked: tools.confirmOp = "" }
            Action { glyph:"check"; label:"Confirm"; danger:true; onClicked: tools.load(tools.confirmOp) }
        }
    }
}
