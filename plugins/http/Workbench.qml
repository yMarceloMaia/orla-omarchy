import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"
import "Model.js" as Model

// The expanded mode: sidebar, tabs, request and response.
RowLayout {
    id: bench
    required property var ui
    required property var service
    readonly property string tab: service.tab
    readonly property var item: service.current
    signal prompt(var question)
    spacing: 0
    function focusUrl() { page.item?.focusUrl?.(); }
    function find() { page.item?.find?.(); }
    function format() { page.item?.format?.(); }
    function section(at) { page.item?.pickSection?.(at); }
    function focusSearch() { side.focusSearch(); }
    // F6 walks sidebar, request and response.
    property int area: 0
    function nextArea(by) {
        area = (area + by + 3) % 3;
        if (area === 0)
            side.focusSearch();
        else if (area === 1)
            focusUrl();
        else
            page.item?.focusResponse?.();
    }

    Sidebar {
        id: side
        Layout.fillWidth: false
        Layout.preferredWidth: bench.service.prefs.sidebar
        Layout.maximumWidth: bench.service.prefs.sidebar
        Layout.fillHeight: true
        ui: bench.ui
        service: bench.service
        onPrompt: question => bench.prompt(question)
    }
    Divider {
        Layout.fillHeight: true
        Layout.rightMargin: 4
        ui: bench.ui
        property real from: 0
        onGrabbed: from = bench.service.prefs.sidebar
        onMoved: by => bench.service.setPref("sidebar", Math.round(Math.max(200, Math.min(420, from + by))))
    }
    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            ListView {
                id: strip
                Layout.fillWidth: true
                implicitHeight: 34
                orientation: ListView.Horizontal
                spacing: 4
                clip: true
                model: bench.service.tabs
                boundsBehavior: Flickable.StopAtBounds
                currentIndex: bench.service.tabs.indexOf(bench.tab)
                highlightMoveDuration: 0
                onCurrentIndexChanged: Qt.callLater(positionViewAtIndex, currentIndex, ListView.Contain)
                Accessible.role: Accessible.PageTabList
                delegate: AbstractButton {
                    id: tabButton
                    required property string modelData
                    readonly property var info: { bench.service.rev; return bench.service.doc && Model.tabExists(bench.service.doc, modelData) ? bench.service.tabInfo(modelData) : {title: ""}; }
                    readonly property var run: bench.service.run(modelData)
                    readonly property bool current: modelData === bench.tab
                    height: 32
                    width: Math.min(230, Math.max(96, words.implicitWidth + 92))
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.role: Accessible.PageTab
                    Accessible.name: info.title
                    onClicked: bench.service.openTab(modelData)
                    TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: bench.prompt({kind: "close", tab: tabButton.modelData}) }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: 8
                        color: tabButton.current ? Qt.alpha(bench.ui.tone, 0.16) : Qt.alpha(bench.ui.ink, tabButton.hovered ? 0.075 : 0.035)
                        border.width: tabButton.visualFocus ? 1.5 : tabButton.current ? 1 : 0
                        border.color: Qt.alpha(bench.ui.tone, tabButton.visualFocus ? 1 : 0.35)
                    }
                    contentItem: RowLayout {
                        spacing: 6
                        Item { implicitWidth: 2 }
                        Text { visible: !!tabButton.info.badge; text: tabButton.info.badge ?? ""; color: bench.ui.method(tabButton.info.method, tabButton.info.kind); font.pixelSize: 10; font.weight: Font.Bold }
                        LineIcon { visible: !!tabButton.info.glyph; width: 13; height: 13; name: tabButton.info.glyph ?? ""; color: bench.ui.muted }
                        Text {
                            id: words
                            Layout.fillWidth: true
                            text: tabButton.info.title
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: tabButton.current ? bench.ui.ink : bench.ui.muted
                            font.pixelSize: 12
                            font.italic: !!tabButton.info.draft
                            font.weight: tabButton.current ? Font.DemiBold : Font.Normal
                        }
                        Rectangle { visible: !!tabButton.run?.running; implicitWidth: 7; implicitHeight: 7; radius: 4; color: bench.ui.tone }
                        IconButton { implicitWidth: 22; implicitHeight: 22; opacity: tabButton.hovered || tabButton.current ? 1 : 0; focusPolicy: Qt.NoFocus; ink: bench.ui.ink; glyph: "close"; onClicked: bench.prompt({kind: "close", tab: tabButton.modelData}) }
                    }
                }
            }
            IconButton { ink: bench.ui.ink; glyph: "plus"; tip: "New request (Ctrl+T)"; onClicked: { bench.service.newRequest(); bench.focusUrl(); } }
        }
        Loader {
            id: page
            Layout.fillWidth: true
            Layout.fillHeight: true
            // A fresh page per tab: editors load their text once, from the document.
            property string shown: ""
            sourceComponent: null
            function turn() {
                sourceComponent = null;
                shown = bench.tab;
                sourceComponent = bench.item ? requestPage : shown.startsWith("run:") ? runnerPage : shown ? levelPage : null;
            }
            Component.onCompleted: turn()
            Connections {
                target: bench
                function onTabChanged() { page.turn(); }
            }
        }
    }
    Component {
        id: levelPage
        LevelEditor {
            ui: bench.ui
            service: bench.service
            tab: page.shown
            onPrompt: question => bench.prompt(question)
        }
    }
    Component {
        id: runnerPage
        RunnerPane {
            ui: bench.ui
            service: bench.service
            folderId: page.shown.slice(4)
        }
    }
    Component {
        id: requestPage
        ColumnLayout {
            id: requestView
            readonly property var item: Model.find(bench.service.doc, page.shown)
            readonly property bool aside: bench.service.prefs.vertical
            spacing: 10
            function focusUrl() { url.focusUrl(); }
            function focusResponse() { reply.forceActiveFocus(); reply.nextItemInFocusChain()?.forceActiveFocus(); }
            function format() { request.format(); }
            function pickSection(at) { request.pick(at); }
            // Ctrl+F searches the side that has the focus.
            function find() {
                let at = bench.Window.activeFocusItem;
                while (at && at !== request)
                    at = at.parent;
                at === request && ["body", "scripts"].includes(request.section) ? request.find() : reply.find();
            }
            UrlBar {
                id: url
                Layout.fillWidth: true
                ui: bench.ui
                service: bench.service
                item: requestView.item
                names: request.names
                onUrlChanged: request.redraw()
            }
            // Placed by hand: two nested layouts would argue over the split.
            Item {
                id: split
                Layout.fillWidth: true
                Layout.fillHeight: true
                readonly property real room: (requestView.aside ? width : height) - 13
                readonly property real first: Math.round(room * bench.service.prefs.split)
                RequestEditor {
                    id: request
                    width: requestView.aside ? split.first : split.width
                    height: requestView.aside ? split.height : split.first
                    clip: true
                    ui: bench.ui
                    service: bench.service
                    item: requestView.item
                }
                Divider {
                    ui: bench.ui
                    flat: !requestView.aside
                    x: requestView.aside ? split.first : 0
                    y: requestView.aside ? 0 : split.first
                    width: requestView.aside ? 13 : split.width
                    height: requestView.aside ? split.height : 13
                    property real from: 0
                    onGrabbed: from = split.first
                    onMoved: by => bench.service.setPref("split", Math.max(0.2, Math.min(0.8, (from + by) / split.room)))
                    onFlipped: bench.service.setPref("vertical", !requestView.aside)
                }
                ResponsePane {
                    id: reply
                    x: requestView.aside ? split.first + 13 : 0
                    y: requestView.aside ? 0 : split.first + 13
                    width: split.width - x
                    height: split.height - y
                    clip: true
                    ui: bench.ui
                    service: bench.service
                    requestId: page.shown
                }
            }
        }
    }
}
