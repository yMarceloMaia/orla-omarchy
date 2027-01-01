import QtQuick
import "Priority.js" as Priority
import "../../components"
import QtQuick.Layouts
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Wayland

ToolButton {
    id: tile
    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
    property bool raisedFill: false
    required property bool compact
    signal toggleCompact()
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: tile.toggleCompact()
    }
    required property int edge
    required property bool vertical
    required property bool leftEdge
    property bool topEdge: false
    required property int maxPanelWidth
    required property int maxPanelHeight
    required property var activity
    required property string errorText
    required property bool busy
    required property color ink
    required property color surface
    property bool glass: false
    property real glassOpacity: 0.72
    property real panelRadius: 12
    property var pushSuggestions: []
    property var pendingRows: []
    readonly property int commentCount: pendingRows.length
    property bool inboxEnabled: true
    readonly property int unreadCount: inboxEnabled ? activity.inbox?.count ?? 0 : 0
    required property var service
    property bool prioritize: true
    readonly property var priority: Priority.badge(activity, commentCount, unreadCount, prioritize)
    readonly property int badgeCount: priority.count
    readonly property color badgeColor: priority.kind === "failure" ? (light ? "#b42336" : "#ff9094")
        : priority.kind === "reviews" ? (light ? "#835600" : "#efbe63")
        : priority.kind === "comments" ? tone : priority.kind === "inbox" ? accent : ink
    ToolTip.visible: hovered && !opened && badgeCount > 0
    ToolTip.delay: 450
    ToolTip.text: priority.label + " · " + badgeCount
    required property color accent
    signal visited(var pr)
    readonly property bool opened: popup.visible
    readonly property bool light: surface.hslLightness > 0.5
    readonly property color tone: light ? "#1a7f37" : "#56d364"
    readonly property color muted: Qt.alpha(ink, 0.66)
    signal refresh()
    width: vertical || compact ? edge : edge + 105
    height: edge
    // The calendar starts on January 1, when the entire grid is a single dot.
    readonly property bool showMark: (activity.weeks?.length ?? 0) < 3 || edge < 30
    padding: edge < 30 ? 2 : 6
    Accessible.name: "GitHub Activity" + (badgeCount ? ", " + priority.label + " " + badgeCount : "")
    onClicked: popup.visible = !popup.visible
    background: TileFace {
        ink: tile.ink
        surface: tile.surface
        tone: tile.tone
        hovered: tile.hovered
        active: tile.opened
        focused: tile.visualFocus
        raised: tile.raisedFill
        vertical: tile.vertical
        leftEdge: tile.leftEdge
        topEdge: tile.topEdge
    }
    contentItem: RowLayout {
        spacing: 7
        Grid {
            visible: !tile.vertical && !tile.compact
            Layout.alignment: Qt.AlignVCenter
            columns: tile.availableHeight < 36 ? 2 : 1
            columnSpacing: 5
            verticalItemAlignment: Grid.AlignVCenter
            Text {
                visible: tile.activity.total !== undefined
                text: Number(tile.activity.total || 0).toLocaleString(Qt.locale(), "f", 0)
                font.pixelSize: 14
                font.bold: true
                color: tile.ink
            }
            Text {
                text: tile.activity.total !== undefined ? "this year" : "GitHub"
                font.pixelSize: 10
                color: tile.ink
            }
        }
        Text {
            visible: tile.showMark
            Layout.fillWidth: true
            Layout.fillHeight: true
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.family: "FiraCode Nerd Font"
            font.pixelSize: Math.round(tile.availableHeight * 0.85)
            color: tile.ink
            text: "\uf09b"
        }
        ContributionGrid {
            visible: !tile.showMark
            Layout.fillWidth: true
            Layout.fillHeight: true
            weeks: tile.activity.weeks || []
            ink: tile.ink
            limit: tile.vertical || tile.compact ? 7 : 18
        }
    }
    Rectangle {
        parent: tile
        visible: tile.pushSuggestions.length > 0 || tile.badgeCount > 0
        readonly property bool small: tile.height < 30
        x: tile.width - width - (small ? 1 : 4)
        y: small ? 1 : 4
        z: 2
        width: tile.badgeCount ? Math.max(height, badge.implicitWidth + (small ? 4 : 7)) : 8
        height: !tile.badgeCount ? 8 : small ? 11 : 16
        radius: height / 2
        color: tile.badgeColor
        border.color: tile.surface
        Text {
            id: badge
            anchors.centerIn: parent
            text: tile.badgeCount || ""
            color: tile.surface
            font.pixelSize: parent.small ? 8 : 10
            font.bold: true
        }
    }
    onInboxEnabledChanged: if (!inboxEnabled && popup.tab === "inbox") popup.tab = "reviews"
    PopupWindow {
        id: popup
        visible: false
        grabFocus: true
        color: "transparent"
        anchor.item: tile
        anchor.edges: tile.vertical ? (tile.leftEdge ? Edges.Right : Edges.Left) : tile.topEdge ? Edges.Bottom : Edges.Top
        anchor.gravity: anchor.edges
        property string tab: "reviews"
        readonly property var group: tile.activity[tab]
        readonly property bool mine: tab === "authored"
        readonly property bool prs: mine || tab === "reviews" || tab === "hidden"
        readonly property string webUrl: tab === "inbox" ? "https://github.com/notifications"
            : tab === "issues" ? "https://github.com/issues?q=" + encodeURIComponent(group?.search || "is:open assignee:@me")
            : "https://github.com/pulls?q=" + encodeURIComponent((tile.activity.search || "is:pr is:open") + (mine ? " author:@me" : " review-requested:@me"))
        onVisibleChanged: if (visible) {
            filter.clear()
            if (!tools.busy && !tools.editing && tools.page !== "receipt") tools.show("")
            tab = tile.priority.tab ? tile.priority.tab
                : tile.pushSuggestions.length ? "authored" : tile.activity.reviews?.count ? "reviews" : tile.activity.authored?.count ? "authored"
                : tile.activity.issues?.count ? "issues" : tile.inboxEnabled ? "inbox" : "reviews"
        }
        onTabChanged: {
            filter.clear()
            list.positionViewAtBeginning()
        }
        implicitWidth: Math.min(530, tile.maxPanelWidth)
        implicitHeight: Math.min(590, tile.maxPanelHeight)
        GlassSurface {
            id: glassFace
            anchors.fill: parent
            radius: tile.panelRadius
            ink: tile.ink
            background: tile.surface
            glass: tile.glass
            glassOpacity: tile.glassOpacity
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            palette.buttonText: tile.ink
            palette.text: tile.ink
            focus: true
            Keys.onEscapePressed: { if (tools.page) tools.back(); else popup.visible = false }
            spacing: 12
            PanelHeader {
                ink: tile.ink
                tone: tile.tone
                title: tile.activity.login ? "GitHub  ·  @" + tile.activity.login : "GitHub"
                subtitle: tile.activity.total !== undefined ? Number(tile.activity.total).toLocaleString(Qt.locale(), "f", 0) + " this year  ·  " + (tile.busy ? "Refreshing…" : "Updated " + Qt.formatTime(new Date(tile.activity.updated), "HH:mm")) : tile.busy ? "Loading your activity…" : ""
                onCloseRequested: popup.visible = false
                actions: [
                IconButton {
                    ink: tile.ink
                    tone: tile.accent
                    primary: true
                    visible: !tools.page
                    enabled: !!tile.activity.login
                    glyph: "folder"
                    label: "Repos"
                    tip: "Repositories, Actions and activity"
                    onClicked: tools.show("repos")
                },
                IconButton {
                    ink: tile.ink
                    tone: tile.tone
                    glyph: "restart"
                    tip: tile.busy ? "Refreshing…" : "Refresh"
                    enabled: !tile.busy && !tools.busy
                    onClicked: tile.refresh()
                }]
            }
            GithubTools {
                id: tools
                tile: tile
            }
            ContributionGrid {
                visible: !tools.page && tile.activity.total !== undefined && popup.height >= 410
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(58, width * 7 / 53)
                weeks: tile.activity.weeks || []; ink: tile.ink
            }
            Label { visible: !!tile.errorText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: tile.errorText; color: tile.light ? "#b03a3a" : "#ff9e9e" }
            SegmentedTabs {
                visible: !tools.page
                Layout.topMargin: 4
                ink: tile.ink
                tone: tile.tone
                current: popup.tab
                model: {
                    const tabs = [
                        {id: "reviews", label: "Reviews", count: tile.activity.reviews?.count ?? "…"},
                        {id: "authored", label: "My PRs", count: tile.activity.authored?.count ?? "…"},
                        {id: "issues", label: "Issues", count: tile.activity.issues?.count ?? "…"},
                        {id: "hidden", label: "Hidden", count: tile.activity.hidden?.count ?? 0}
                    ]
                    if (tile.inboxEnabled)
                        tabs.unshift({id: "inbox", label: "Inbox", count: tile.activity.inbox?.error ? "!" : tile.activity.inbox?.count ?? "…"})
                    return tabs
                }
                onPicked: id => popup.tab = id
            }
            RowLayout {
                visible: !tools.page
                Layout.fillWidth: true
                TextField {
                    id: filter
                    Layout.fillWidth: true
                    color: tile.ink
                    placeholderTextColor: tile.muted
                    placeholderText: popup.tab === "inbox" ? "Filter by repository, reason or title" : "Filter by repository, title or label"
                    selectByMouse: true
                    leftPadding: 10
                    background: Rectangle {
                        radius: 7
                        color: Qt.alpha(tile.ink, 0.045)
                        border.color: filter.activeFocus ? tile.accent : Qt.alpha(tile.ink, 0.12)
                    }
                    onTextChanged: list.positionViewAtBeginning()
                }
                IconButton {
                    visible: popup.mine && tile.pushSuggestions.length > 0
                    ink: tile.ink
                    tone: tile.accent
                    primary: true
                    glyph: "plus"
                    label: "New PR (" + tile.pushSuggestions.length + ")"
                    onClicked: tools.show("pushes", {})
                }
                IconButton {
                    visible: popup.tab === "issues"
                    ink: tile.ink
                    tone: tile.accent
                    glyph: "plus"
                    label: "New issue"
                    enabled: !!tile.activity.login
                    onClicked: tools.show("choose")
                }
            }
            ListView {
                id: list
                visible: !tools.page
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true
                model: {
                    const query = filter.text.trim().toLowerCase()
                    const rows = (popup.group?.rows || []).filter(item => !query ||
                        [item.repo, item.reason, item.title, item.number, item.head, ...(item.labels || [])]
                            .join(" ").toLowerCase().includes(query))
                    return popup.mine ? Priority.sortAuthored(rows, tile.service.newestFirst, tile.prioritize, tile.pendingRows) : rows
                }
                ScrollBar.vertical: ScrollBar {}
                delegate: ToolButton {
                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                    required property var modelData
                    width: list.width
                    readonly property bool hasPendingComments: popup.mine && tile.pendingRows.some(pr => pr.id === modelData.id)
                    onClicked: {
                        if (Qt.openUrlExternally(modelData.url) && popup.mine)
                            tile.visited(modelData);
                    }
                    id: row
                    function openDetails() {
                        if (modelData.savedOnly) {
                            Qt.openUrlExternally(modelData.url)
                            return
                        }
                        tools.show(popup.prs ? "pr" : popup.tab === "issues" ? "issue" : "notification", modelData)
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: row.openDetails()
                    }
                    Keys.onMenuPressed: openDetails()
                    Accessible.name: modelData.title + ", " + modelData.repo
                    ToolTip.visible: (hovered || visualFocus) && !tools.page && !moreButton.hovered && !hideButton.hovered
                    ToolTip.text: [modelData.title, summary.branch, summary.review].filter(Boolean).join("\n").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
                    ToolTip.delay: 750
                    padding: 8
                    verticalPadding: popup.prs ? 12 : 8
                    rightPadding: popup.prs ? 74 : 42
                    IconButton {
                        id: hideButton
                        visible: popup.prs
                        anchors.right: moreButton.left
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        ink: tile.ink
                        glyph: popup.tab === "hidden" ? "eye" : "eye-off"
                        tip: popup.tab === "hidden" ? "Restore PR" : "Hide PR"
                        onClicked: tile.service.toggleHidden(row.modelData)
                    }
                    IconButton {
                        anchors.right: parent.right
                        anchors.rightMargin: 5
                        anchors.verticalCenter: parent.verticalCenter
                        id: moreButton
                        glyph: row.modelData.savedOnly ? "external" : "more"
                        ink: tile.ink
                        tone: tile.accent
                        tip: row.modelData.savedOnly ? "Open on GitHub" : "More actions"
                        onClicked: row.openDetails()
                    }
                    background: Rectangle {
                        color: row.hasPendingComments ? Qt.alpha(tile.tone, row.hovered ? 0.16 : 0.09) : row.hovered ? Qt.alpha(tile.ink, 0.045) : "transparent"
                        radius: 8
                        border.width: row.visualFocus ? 1.5 : 0
                        border.color: tile.tone
                    }
                    contentItem: ColumnLayout {
                        spacing: 4
                        PullRequestSummary {
                            id: summary
                            visible: !!row.modelData.head
                            Layout.fillWidth: true
                            pr: row.modelData
                            paletteSource: tile
                            pending: row.hasPendingComments
                        }
                        Text {
                            visible: !summary.visible
                            Layout.fillWidth: true
                            text: row.modelData.title
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: tile.ink
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                        Text {
                            visible: !summary.visible
                            Layout.fillWidth: true
                            text: row.modelData.reason || row.modelData.labels?.join("  ·  ") || "Assigned to you"
                            color: tile.accent
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.pixelSize: 12
                        }
                        RowLayout {
                            visible: !summary.visible
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: row.modelData.repo + (row.modelData.number ? " #" + row.modelData.number : "")
                                textFormat: Text.PlainText
                                elide: Text.ElideMiddle
                                color: tile.muted
                                font.pixelSize: 11
                            }
                            Text {
                                text: row.modelData.updated ? Qt.formatDateTime(new Date(row.modelData.updated), "MMM d  HH:mm") : ""
                                color: tile.muted
                                font.pixelSize: 11
                            }
                        }
                    }
                }
                Label {
                    anchors.centerIn: parent
                    width: parent.width - 16
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    visible: !list.count && tile.activity.total !== undefined
                    text: filter.text ? "No matching items." : popup.group?.error || ({
                        inbox: popup.group?.limited ? "No matches in the latest 100 notifications." : "No unread notifications.",
                        hidden: "Use the crossed-out eye on a PR to hide it here.",
                        reviews: "Nobody is waiting on your review.",
                        authored: "You have no open pull requests.",
                        issues: "No open issues assigned to you."
                    })[popup.tab]
                    color: tile.muted
                }
            }
            RowLayout {
                visible: !tools.page
                Layout.fillWidth: true
                SegmentedTabs {
                    visible: popup.mine
                    enabled: !!tile.activity.login
                    ink: tile.ink
                    tone: tile.tone
                    current: tile.service.newestFirst ? "newest" : "priority"
                    model: [{id:"priority", label:"Priority"}, {id:"newest", label:"Newest first"}]
                    onPicked: id => {
                        tile.service.setNewestFirst(id === "newest")
                        list.positionViewAtBeginning()
                    }
                }
                Label {
                    Layout.fillWidth: true
                    text: popup.group?.count > list.count ? "Showing " + list.count + " of " + popup.group.count
                        : popup.tab === "inbox" ? (popup.group?.limited ? "Latest 100 before filtering" : "Unread notifications")
                        : popup.tab === "hidden" ? "Hidden on this device · Select the eye to restore"
                        : popup.tab === "issues" ? "Assigned to you" : popup.mine ? "" : "Review requested"
                    elide: Text.ElideRight
                    color: tile.muted
                    font.pixelSize: 12
                }
                IconButton {
                    ink: tile.ink
                    tone: tile.accent
                    glyph: "external"
                    visible: popup.tab !== "hidden"
                    label: "View on GitHub"
                    onClicked: Qt.openUrlExternally(popup.webUrl)
                }
            }
        }
    }
}
