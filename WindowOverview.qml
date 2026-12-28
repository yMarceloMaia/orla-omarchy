import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "components"

PanelWindow {
    id: overview

    required property var windows
    required property int workspace
    required property var workspaces
    required property string activeAddress
    required property color surface
    required property color ink
    required property color accent
    // The dim wash behind the card: the theme's menu scrim, as Omarchy's menu draws it.
    property color scrim: Qt.alpha(surface, 0.5)
    property bool motion: true
    property int selectionWorkspace: workspace
    signal selected(string address)
    signal dismissed
    signal workspaceRequested(int id)

    readonly property int workspaceIndex: workspaces.findIndex(item => item.id === workspace)
    readonly property string workspaceName: workspaces[workspaceIndex]?.name || String(workspace)
    readonly property color muted: Qt.alpha(ink, 0.68)
    readonly property color line: Qt.alpha(ink, 0.13)
    readonly property color tileSurface: Qt.tint(surface, Qt.alpha(ink, 0.047))
    readonly property color selectedSurface: Qt.tint(tileSurface, Qt.alpha(accent, 0.10))
    readonly property int columns: Math.max(1, Math.min(4, windows.length, Math.floor((screen.width - 60) / 252)))
    readonly property int cardWidth: Math.min(314, Math.floor((screen.width - 60) / columns))
    readonly property int cardHeight: Math.min(190, Math.round(cardWidth * 0.58)) + 85
    readonly property int rows: Math.ceil(windows.length / columns)
    readonly property var selectedWindow: windows[grid.currentIndex]
    // The window covers the screen, so the scrim can dim (and Hyprland blur) everything behind the card.
    anchors.left: true
    anchors.right: true
    anchors.top: true
    anchors.bottom: true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "orla-window-overview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    function choose(index) {
        const window = windows[index];
        if (window)
            selected(window.address);
    }

    function stepWorkspace(delta) {
        const next = workspaces[workspaceIndex + delta];
        if (next)
            workspaceRequested(next.id);
    }

    // Steps the selection, wrapping around at either end like an Alt+Tab switcher.
    function step(delta) {
        syncWorkspaceSelection();
        if (!grid.count)
            return;
        grid.currentIndex = ((grid.currentIndex < 0 ? 0 : grid.currentIndex) + delta % grid.count + grid.count) % grid.count;
        grid.positionViewAtIndex(grid.currentIndex, GridView.Contain);
    }

    function chooseCurrent() {
        syncWorkspaceSelection();
        if (selectedWindow)
            selected(selectedWindow.address);
        else
            dismissed();
    }

    function resetSelection() {
        selectionWorkspace = workspace;
        grid.forceLayout();
        const index = windows.findIndex(window => window.address === activeAddress);
        grid.currentIndex = windows.length ? Math.max(0, index) : -1;
        grid.positionViewAtBeginning();
        if (grid.currentIndex >= 0)
            grid.positionViewAtIndex(grid.currentIndex, GridView.Contain);
    }

    function syncWorkspaceSelection() {
        if (selectionWorkspace !== workspace)
            resetSelection();
    }

    onWorkspaceChanged: Qt.callLater(syncWorkspaceSelection)

    component Caption: Label {
        color: overview.ink
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }

    component KeyCap: Rectangle {
        id: cap
        required property string text
        color: Qt.alpha(overview.ink, 0.048)
        border.color: overview.line
        radius: 5
        implicitWidth: keyLabel.implicitWidth + 12
        implicitHeight: 22
        Caption {
            id: keyLabel
            anchors.centerIn: parent
            text: cap.text
            color: overview.muted
            font.pixelSize: 11
            font.weight: Font.Medium
        }
    }

    Rectangle {
        id: scrimFill
        anchors.fill: parent
        color: overview.scrim
        opacity: 0
        Component.onCompleted: opacity = 1
        Behavior on opacity {
            enabled: overview.motion
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }
    }
    // A click outside the card closes it, as in Omarchy's menu.
    MouseArea {
        anchors.fill: parent
        onClicked: overview.dismissed()
    }

    Item {
        anchors.centerIn: parent
        width: Math.min(overview.screen.width - 24, Math.max(390, overview.columns * overview.cardWidth + 36))
        height: Math.min(overview.screen.height - 32, Math.ceil(contentLayout.implicitHeight + navigation.anchors.topMargin + navigation.anchors.bottomMargin))
        opacity: 0
        scale: overview.motion ? 0.97 : 1
        Component.onCompleted: {
            opacity = 1;
            scale = 1;
        }
        Behavior on opacity {
            enabled: overview.motion
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            enabled: overview.motion
            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }
        // Swallows clicks on the card's own background, so only the scrim dismisses.
        MouseArea {
            anchors.fill: parent
        }
    Rectangle {
        anchors.fill: parent
        radius: 19
        color: overview.surface
        border.color: overview.line
    }

    FocusScope {
        id: navigation
        anchors.fill: parent
        anchors.margins: 18
        focus: true
        Component.onCompleted: {
            overview.resetSelection();
            forceActiveFocus();
        }
        Keys.priority: Keys.BeforeItem
        Keys.onEscapePressed: overview.dismissed()
        Keys.onReturnPressed: overview.choose(grid.currentIndex)
        Keys.onEnterPressed: overview.choose(grid.currentIndex)
        Keys.onLeftPressed: if (grid.currentIndex > 0) grid.currentIndex--
        Keys.onRightPressed: if (grid.currentIndex < grid.count - 1) grid.currentIndex++
        Keys.onUpPressed: overview.stepWorkspace(-1)
        Keys.onDownPressed: overview.stepWorkspace(1)
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                overview.step(event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1);
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                grid.currentIndex = event.key === Qt.Key_Home ? 0 : grid.count - 1;
                event.accepted = true;
            }
        }

        ColumnLayout {
            id: contentLayout
            anchors.fill: parent
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    spacing: 3
                    Caption {
                        text: Tr.t("Workspace %1").arg(overview.workspaceName)
                        font.pixelSize: 24
                        font.weight: Font.DemiBold
                    }
                    Caption {
                        text: Tr.n(overview.windows.length, "1 window", "%1 windows")
                        color: overview.muted
                        font.pixelSize: 12
                    }
                }
                Item {
                    Layout.fillWidth: true
                }
                ToolButton {
                    id: closeButton
                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                    implicitWidth: 32
                    implicitHeight: 32
                    Accessible.name: Tr.t("Close window overview")
                    onClicked: overview.dismissed()
                    contentItem: Caption {
                        text: "×"
                        font.pixelSize: 20
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        radius: 8
                        color: Qt.alpha(overview.ink, closeButton.hovered ? 0.12 : 0.05)
                        border.color: closeButton.visualFocus ? overview.accent : overview.line
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: overview.line
            }
            GridView {
                id: grid
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: overview.rows ? overview.rows * cellHeight : 92
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: overview.rows ? overview.columns * overview.cardWidth : Infinity
                cellWidth: overview.cardWidth
                cellHeight: overview.cardHeight
                model: overview.windows
                clip: true
                keyNavigationEnabled: false
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height + 0.5
                ScrollBar.vertical: ScrollBar {
                    policy: grid.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                }
                delegate: ToolButton {
                    id: card
                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                    required property int index
                    required property var modelData
                    readonly property var app: DesktopEntries.heuristicLookup(modelData.initialClass || modelData.class)
                    readonly property bool current: GridView.isCurrentItem
                    readonly property bool focusedWindow: !modelData.parked && modelData.address === overview.activeAddress
                    readonly property string title: modelData.title || app?.name || modelData.class || Tr.t("Window")
                    width: grid.cellWidth - 8
                    height: grid.cellHeight - 8
                    padding: 8
                    hoverEnabled: true
                    Accessible.name: title + (modelData.parked ? " · " + Tr.t("Minimized") : "")
                    onClicked: overview.choose(index)
                    background: Rectangle {
                        radius: 12
                        color: card.current ? overview.selectedSurface : card.hovered ? Qt.tint(overview.tileSurface, Qt.alpha(overview.ink, 0.045)) : overview.tileSurface
                        border.color: card.current || card.visualFocus ? overview.accent : overview.line
                        border.width: card.current ? 2 : 1
                    }
                    contentItem: ColumnLayout {
                        spacing: 6
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 7
                            Image {
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                sourceSize: Qt.size(36, 36)
                                fillMode: Image.PreserveAspectFit
                                source: Quickshell.iconPath(card.app?.icon || "application-x-executable", true)
                            }
                            Caption {
                                Layout.fillWidth: true
                                text: card.app?.name || card.modelData.class || Tr.t("Window")
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                            Rectangle {
                                visible: card.modelData.parked || card.focusedWindow
                                implicitWidth: stateLabel.implicitWidth + 12
                                implicitHeight: 21
                                radius: 6
                                color: Qt.alpha(card.focusedWindow ? overview.accent : overview.ink, card.focusedWindow ? 0.14 : 0.07)
                                Caption {
                                    id: stateLabel
                                    anchors.centerIn: parent
                                    text: card.modelData.parked ? Tr.t("Minimized") : Tr.t("Focused")
                                    color: card.focusedWindow ? overview.ink : overview.muted
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                }
                            }
                        }
                        WindowThumb {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            color: Qt.tint(overview.surface, Qt.alpha(overview.ink, 0.085))
                            client: card.modelData
                        }
                        Caption {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            text: card.title
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                    }
                }
                Caption {
                    anchors.centerIn: parent
                    visible: grid.count === 0
                    text: Tr.t("No windows in this workspace")
                    color: overview.muted
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: overview.line
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                KeyCap {
                    visible: grid.count > 0
                    text: "← →"
                }
                Caption {
                    visible: grid.count > 0
                    text: Tr.t("Windows")
                    color: overview.muted
                    font.pixelSize: 11
                }
                KeyCap {
                    visible: overview.workspaces.length > 1
                    text: "↑ ↓"
                }
                Caption {
                    visible: overview.workspaces.length > 1
                    text: Tr.t("Workspaces")
                    color: overview.muted
                    font.pixelSize: 11
                }
                Item {
                    Layout.fillWidth: true
                }
                KeyCap {
                    visible: grid.count > 0
                    text: "Enter"
                }
                Caption {
                    visible: grid.count > 0
                    text: overview.selectedWindow?.parked ? Tr.t("Restore") : Tr.t("Focus")
                    color: overview.ink
                    font.pixelSize: 11
                    Layout.rightMargin: 8
                }
                KeyCap {
                    text: "Esc"
                }
                Caption {
                    text: Tr.t("Close")
                    color: overview.muted
                    font.pixelSize: 11
                }
            }
        }
    }
    }
}
