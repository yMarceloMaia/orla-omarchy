import QtQuick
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
    required property int maxPanelWidth
    required property int maxPanelHeight
    required property var data
    required property string errorText
    required property bool busy
    required property color ink
    required property color surface
    property bool glass: false
    property real glassOpacity: 0.5
    property real panelRadius: 12
    property var pushSuggestions: []
    property var pendingRows: []
    readonly property int commentCount: pendingRows.length
    signal visited(var pr)
    readonly property bool opened: popup.visible
    readonly property bool light: surface.hslLightness > 0.5
    readonly property color tone: light ? "#1a7f37" : "#56d364"
    readonly property color muted: Qt.alpha(ink, 0.66)
    signal refresh()
    width: vertical || compact ? edge : edge + 105
    height: edge
    padding: 6
    Accessible.name: "GitHub Activity" + (commentCount ? ", " + commentCount + " pull requests with comments" : "")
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
    }
    contentItem: RowLayout {
        spacing: 7
        Column {
            visible: !tile.vertical && !tile.compact
            Text { text: Number(tile.data.total || 0).toLocaleString(Qt.locale(), "f", 0); visible: tile.data.total !== undefined; font.bold: true; color: tile.ink }
            Text { text: tile.data.total !== undefined ? "this year" : "GitHub"; font.pixelSize: 10; color: tile.ink }
        }
        ContributionGrid {
            Layout.fillWidth: true
            Layout.fillHeight: true
            weeks: tile.data.weeks || []
            ink: tile.ink
            limit: tile.vertical || tile.compact ? 7 : 18
        }
    }
    Rectangle {
        parent: tile
        visible: tile.pushSuggestions.length > 0 || tile.commentCount > 0
        x: tile.width - width - 4
        y: 4
        z: 2
        width: tile.commentCount ? Math.max(16, badge.implicitWidth + 7) : 8
        height: tile.commentCount ? 16 : 8
        radius: height / 2
        color: tile.commentCount ? tile.tone : tile.ink
        border.color: tile.surface
        Text {
            id: badge
            anchors.centerIn: parent
            text: tile.commentCount || ""
            color: tile.surface
            font.pixelSize: 10
            font.bold: true
        }
    }
    PopupWindow {
        id: popup
        visible: false
        grabFocus: true
        color: "transparent"
        anchor.item: tile
        anchor.edges: tile.vertical ? (tile.leftEdge ? Edges.Right : Edges.Left) : Edges.Top
        anchor.gravity: anchor.edges
        property bool reviews: true
        readonly property var group: reviews ? tile.data.reviews : tile.data.authored
        onVisibleChanged: if (visible)
            reviews = !tile.commentCount && (!!tile.data.reviews?.count || !tile.data.authored?.count)
        onReviewsChanged: list.positionViewAtBeginning()
        implicitWidth: Math.min(470, tile.maxPanelWidth)
        implicitHeight: Math.min(450, tile.maxPanelHeight)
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
            Keys.onEscapePressed: popup.visible = false
            spacing: 12
            PanelHeader {
                ink: tile.ink
                tone: tile.tone
                title: "GitHub"
                subtitle: tile.data.total !== undefined ? Number(tile.data.total).toLocaleString(Qt.locale(), "f", 0) + " contributions this year" : tile.busy ? "Loading your activity…" : ""
                onCloseRequested: popup.visible = false
                actions: IconButton {
                    ink: tile.ink
                    tone: tile.tone
                    glyph: "restart"
                    tip: tile.busy ? "Refreshing…" : "Refresh"
                    enabled: !tile.busy
                    onClicked: tile.refresh()
                }
            }
            ContributionGrid {
                visible: tile.data.total !== undefined
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(58, width * 7 / 53)
                weeks: tile.data.weeks || []; ink: tile.ink
            }
            ColumnLayout {
                visible: tile.pushSuggestions.length > 0
                Layout.fillWidth: true
                spacing: 2
                SectionLabel {
                    ink: tile.ink
                    title: "Pushed, no pull request yet"
                    count: tile.pushSuggestions.length
                    countColor: tile.tone
                }
                Repeater {
                    model: tile.pushSuggestions
                    delegate: RowLayout {
                        id: suggestion
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Label {
                                Layout.fillWidth: true
                                text: suggestion.modelData.branch
                                textFormat: Text.PlainText
                                elide: Text.ElideMiddle
                                color: tile.ink
                                font.pixelSize: 13
                                font.weight: Font.Medium
                            }
                            Label {
                                Layout.fillWidth: true
                                text: suggestion.modelData.repo
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.pixelSize: 12
                                color: tile.muted
                            }
                        }
                        IconButton {
                            ink: tile.ink
                            tone: tile.tone
                            primary: true
                            glyph: "external"
                            label: "Open PR"
                            onClicked: Qt.openUrlExternally(suggestion.modelData.url)
                        }
                    }
                }
            }
            Label { visible: !!tile.errorText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: tile.errorText; color: tile.light ? "#b03a3a" : "#ff9e9e" }
            SegmentedTabs {
                Layout.topMargin: 4
                ink: tile.ink
                tone: tile.tone
                current: popup.reviews ? "reviews" : "mine"
                model: [
                    {id: "reviews", label: "Review requests", count: tile.data.reviews?.count ?? "…"},
                    {id: "mine", label: "My pull requests", count: tile.data.authored?.count ?? "…"}
                ]
                onPicked: id => popup.reviews = id === "reviews"
            }
            ListView {
                id: list
                Layout.fillWidth: true; Layout.fillHeight: true
                clip: true
                model: popup.reviews || !tile.commentCount ? popup.group?.rows || []
                    : tile.pendingRows.concat(popup.group.rows.filter(pr => !tile.pendingRows.some(item => item.id === pr.id)))
                ScrollBar.vertical: ScrollBar {}
                delegate: ToolButton {
                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                    required property var modelData
                    width: list.width
                    readonly property bool hasPendingComments: !popup.reviews && tile.pendingRows.some(pr => pr.id === modelData.id)
                    onClicked: {
                        if (Qt.openUrlExternally(modelData.url) && !popup.reviews)
                            tile.visited(modelData);
                    }
                    id: row
                    ToolTip.visible: branches.truncated && (hovered || visualFocus)
                    ToolTip.text: branches.text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
                    ToolTip.delay: 500
                    padding: 8
                    background: Rectangle {
                        color: row.hasPendingComments ? Qt.alpha(tile.tone, row.hovered ? 0.16 : 0.09) : row.hovered ? Qt.alpha(tile.ink, 0.045) : "transparent"
                        radius: 8
                        border.width: row.visualFocus ? 1.5 : 0
                        border.color: tile.tone
                    }
                    contentItem: ColumnLayout {
                        spacing: 4
                        Text {
                            Layout.fillWidth: true
                            text: row.modelData.title; textFormat: Text.PlainText; elide: Text.ElideRight
                            color: tile.ink; font.pixelSize: 13; font.weight: Font.Medium
                        }
                        Text {
                            id: branches
                            Layout.fillWidth: true
                            visible: !!row.modelData.head && !!row.modelData.base
                            text: visible ? row.modelData.head + " → " + row.modelData.base : ""
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                            color: Qt.alpha(tile.ink, 0.82)
                            font.pixelSize: 12
                        }
                        Label {
                            visible: row.modelData.conflict === true
                            text: "Merge conflict"
                            color: tile.light ? "#b03a3a" : "#ff9e9e"
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: row.modelData.repo + " #" + row.modelData.number
                                textFormat: Text.PlainText; elide: Text.ElideMiddle
                                color: Qt.alpha(tile.ink, 0.72); font.pixelSize: 11
                            }
                            Text {
                                visible: row.modelData.comments > 0
                                text: row.modelData.comments === 1 ? "1 comment" : row.modelData.comments + " comments"
                                color: row.hasPendingComments ? tile.tone : tile.muted
                                font.pixelSize: 11
                                font.bold: row.hasPendingComments
                            }
                            Rectangle {
                                width: 7; height: 7; radius: 4
                                color: ({SUCCESS:"#39ad67", FAILURE:"#e96865", ERROR:"#e96865", PENDING:"#d3a546", EXPECTED:"#d3a546"})[row.modelData.checks] || Qt.alpha(tile.ink, 0.38)
                            }
                            Text {
                                text: ({SUCCESS:"Passed", FAILURE:"Failed", ERROR:"Error", PENDING:"Pending", EXPECTED:"Waiting", NONE:"No checks"})[row.modelData.checks] || "No checks"
                                color: tile.muted; font.pixelSize: 11
                            }
                        }
                    }
                }
                Label { anchors.centerIn: parent; visible: !list.count && tile.data.total !== undefined; text: popup.reviews ? "Nobody is waiting on your review." : "You have no open pull requests."; color: tile.muted }
            }
            IconButton {
                visible: popup.group?.count > list.count
                Layout.alignment: Qt.AlignRight
                ink: tile.ink
                tone: tile.tone
                glyph: "external"
                label: "View all " + (popup.group?.count ?? "") + " on GitHub"
                onClicked: Qt.openUrlExternally("https://github.com/pulls?q=" + encodeURIComponent(tile.data.search + " " + (popup.reviews ? "review-requested:@me" : "author:@me")))
            }
        }
    }
}
