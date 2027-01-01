import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import Quickshell
import "components"

FloatingWindow {
    id: page
    required property bool lightMode
    required property bool motion
    required property color systemAccent
    required property color themeInk
    required property color glassTop
    required property color glassBottom
    required property color glassFace
    required property color glassOutline
    required property real glassOpacity
    required property real glassTransparency
    required property real panelGlassTransparency
    required property bool blurAvailable
    readonly property bool panelsFollowDock: !Number.isFinite(cfg.panelGlassTransparency)
    required property int dockExtraThickness
    property real dockRounding: 21
    readonly property real roundingPreview: roundingSlider.value
    readonly property real glassPreviewTransparency: glassSlider.value
    readonly property real panelGlassPreviewTransparency: panelGlassSlider.value
    required property var catalog
    required property var cfg
    signal edited(string key, var value)
    signal requested(string action)
    signal shareAgain()
    // The monitor whose settings show, or none for what they all share.
    property string monitor: ""
    required property var monitors
    required property var profiles
    signal profileRequested(string action, string name)
    property bool customized: false
    // Settings that are the same on every monitor only show while all of them are chosen.
    readonly property bool everywhere: !monitor || section >= 4
    onMonitorsChanged: if (!monitors.includes(monitor)) monitor = ""
    property bool arranging: false

    title: "Orla · " + Tr.t("Settings")
    visible: false
    implicitWidth: 860
    implicitHeight: 720
    minimumSize: Qt.size(440, 400)
    color: lightMode ? "#eff0f5" : "#202127"

    readonly property color ink: lightMode ? "#24252d" : "#f3f2f6"
    readonly property color muted: lightMode ? "#555965" : "#b9b9c4"
    readonly property color accent: lightMode ? Qt.darker(systemAccent, 1.25) : Qt.lighter(systemAccent, 1.35)
    readonly property color line: Qt.alpha(ink, 0.13)
    readonly property color panel: Qt.tint(color, Qt.alpha(ink, lightMode ? 0.025 : 0.04))
    readonly property bool compactLayout: settingsFrame.width < 685
    readonly property string dockLayout: cfg.dockLayout || (cfg.islands ? "islands" : "bar")
    readonly property string finish: cfg.dockFinish || "classic"
    readonly property bool slim: dockLayout === "slim"
    readonly property bool supportsFinish: !slim && dockLayout !== "islands" && dockLayout !== "omarchy"
    readonly property bool adjustableShape: supportsFinish && dockLayout !== "notch"
    readonly property bool glassFinish: supportsFinish && finish === "glass"
    readonly property bool stretches: adjustableShape && dockLayout !== "segments"
    // Where the dock runs along a whole edge, things can stand at its ends too. The key is the dock's own (shell.qml).
    readonly property bool wholeEdge: dockLayout === "omarchy" || cfg.fillEdge === true && stretches
    readonly property string arrangementKey: wholeEdge ? "edgeLayout" : "rowLayout"
    readonly property var layouts: [
        {id: "bar", name: Tr.t("Bar"), hint: Tr.t("One floating background behind all the icons.")},
        {id: "islands", name: Tr.t("Islands"), hint: Tr.t("No background: icons and widgets sit on the wallpaper.")},
        {id: "segments", name: Tr.t("Segments"), hint: Tr.t("Islands you can split, join and place along the edge.")},
        {id: "shelf", name: Tr.t("3D Shelf"), hint: Tr.t("Icons stand on a shelf drawn in perspective.")},
        {id: "notch", name: "Notch", hint: Tr.t("Grows out of the screen edge with curved ends.")},
        {id: "omarchy", name: "Omarchy", hint: Tr.t("Runs along the whole edge in the system bar's colors.")},
        {id: "slim", name: "Slim", hint: Tr.t("As thin as the system bar, with small icons.")}
    ]
    readonly property string layoutName: layouts.find(entry => entry.id === dockLayout)?.name ?? ""
    readonly property var sections: [
        {name: Tr.t("Layout"), glyph: "dock", hint: Tr.t("The dock's shape, place and size")},
        {name: Tr.t("Appearance"), glyph: "drop", hint: Tr.t("Colors, finish and transparency")},
        {name: Tr.t("Behavior"), glyph: "sliders", hint: Tr.t("Hiding, animations and windows")},
        {name: Tr.t("Widgets"), glyph: "grid", hint: Tr.t("Drag a widget along the dock to change its place")},
        {name: Tr.t("Folders"), glyph: "folder", hint: Tr.t("Keep the folders you use most on the dock")},
        {name: Tr.t("Profiles"), glyph: "save", hint: Tr.t("Save how the dock is set up and go back to it anytime")}
    ]
    property int section: 0
    onSectionChanged: if (scroll?.contentItem) scroll.contentItem.contentY = 0

    function enabledWidgets() {
        let count = 0;
        for (let i = 0; i < catalog.count; ++i) {
            const widget = catalog.get(i);
            if (cfg[widget.setting] ?? widget.defaultOn) ++count;
        }
        return count;
    }

    component SettingsLabel: C.Label {
        color: page.ink
        textFormat: Text.PlainText
        font.pixelSize: 13
    }

    component SettingsNote: SettingsLabel {
        Layout.fillWidth: true
        color: page.muted
        font.pixelSize: 12
        wrapMode: Text.WordWrap
    }

    // What a setting is called and, in one sentence, what it does.
    component SettingsText: ColumnLayout {
        id: words
        property string title
        property string detail
        spacing: 2
        SettingsLabel {
            Layout.fillWidth: true
            text: words.title
            font.weight: Font.Medium
            wrapMode: Text.WordWrap
        }
        SettingsNote {
            visible: !!words.detail
            text: words.detail
        }
    }

    // Settings that belong together: a quiet heading over one card, with a hairline between rows.
    component SettingsGroup: ColumnLayout {
        id: group
        property string title
        default property alias rows: body.data
        Layout.fillWidth: true
        spacing: 7
        SettingsLabel {
            visible: !!group.title
            Layout.leftMargin: 2
            text: group.title
            color: page.muted
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: body.implicitHeight
            radius: 10
            color: page.panel
            border.color: page.line
            ColumnLayout {
                id: body
                width: parent.width
                spacing: 0
            }
        }
    }

    component SettingsRule: Rectangle {
        // The first visible row has none.
        property Item row: parent
        visible: row.y > 0
        x: 14
        width: parent.width - 28
        height: 1
        color: page.line
    }

    // A setting with its control on the right, or below the text where the window is narrow.
    component SettingsRow: Item {
        id: row
        property string title
        property string detail
        default property alias control: slot.data
        Layout.fillWidth: true
        implicitHeight: Math.max(54, line.implicitHeight + 22)
        SettingsRule {}
        GridLayout {
            id: line
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            columns: page.compactLayout ? 1 : 2
            columnSpacing: 18
            rowSpacing: 8
            SettingsText {
                Layout.fillWidth: true
                title: row.title
                detail: row.detail
            }
            RowLayout {
                id: slot
                Layout.fillWidth: page.compactLayout
                spacing: 8
            }
        }
    }

    component SettingsAction: C.Button {
        id: button
        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
        implicitHeight: 32
        leftPadding: 12
        rightPadding: 12
        hoverEnabled: true
        opacity: enabled ? 1 : 0.45
        contentItem: SettingsLabel {
            text: button.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 7
            color: Qt.alpha(page.ink, button.hovered ? 0.11 : 0.055)
            border.color: button.visualFocus ? page.accent : page.line
        }
    }

    component SettingsNavItem: C.Button {
        id: item
        required property string glyph
        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
        hoverEnabled: true
        leftPadding: page.compactLayout ? 3 : 12
        rightPadding: page.compactLayout ? 3 : 10
        implicitHeight: 38
        contentItem: RowLayout {
            spacing: 10
            LineIcon {
                visible: !page.compactLayout
                name: item.glyph
                color: item.checked ? page.accent : page.muted
            }
            SettingsLabel {
                Layout.fillWidth: true
                text: item.text
                horizontalAlignment: page.compactLayout ? Text.AlignHCenter : Text.AlignLeft
                font.weight: item.checked ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
            }
        }
        background: Rectangle {
            radius: 8
            color: item.checked ? Qt.alpha(page.accent, 0.15) : item.hovered ? Qt.alpha(page.ink, 0.06) : "transparent"
            border.color: item.visualFocus ? page.accent : "transparent"
        }
    }

    // One of a few options. An option can explain itself: its hint shows while it is selected.
    component SettingsChoice: SettingsRow {
        id: choice
        required property var options
        required property string setting
        required property string selected
        detail: options.find(option => option.id === selected)?.hint ?? ""
        SegmentedTabs {
            ink: page.ink
            tone: page.accent
            motion: page.motion
            model: choice.options
            current: choice.selected
            onPicked: id => page.edited(choice.setting, id)
        }
    }

    component SettingsRange: SettingsRow {
        id: range
        required property string unit
        required property string setting
        required property real savedValue
        // What "Use default" saves, and whether the setting already has it.
        property var fallback: null
        property bool atDefault: savedValue === fallback
        property alias from: slider.from
        property alias to: slider.to
        property alias stepSize: slider.stepSize
        readonly property real value: slider.value
        IconButton {
            // Keeps its place beside the text, so nothing moves when it shows up.
            visible: enabled || !page.compactLayout
            opacity: enabled ? 1 : 0
            enabled: !range.atDefault
            ink: page.ink
            glyph: "restart"
            tip: Tr.t("Use default")
            Accessible.name: Tr.t("Use default for %1").arg(range.title)
            onClicked: page.edited(range.setting, range.fallback)
        }
        C.Slider {
            id: slider
            Layout.fillWidth: page.compactLayout
            Layout.preferredWidth: 190
            implicitHeight: 29
            Accessible.name: range.title
            value: range.savedValue
            background: Rectangle {
                x: slider.leftPadding
                y: (slider.height - height) / 2
                width: slider.availableWidth
                height: 4
                radius: 2
                color: Qt.alpha(page.ink, 0.15)
                Rectangle {
                    width: parent.width * slider.visualPosition
                    height: parent.height
                    radius: 2
                    color: page.accent
                }
            }
            handle: Rectangle {
                x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                y: (slider.height - height) / 2
                width: 16
                height: width
                radius: width / 2
                color: page.accent
                border.color: slider.visualFocus ? page.ink : page.panel
                border.width: 2
            }
            onPressedChanged: if (!pressed && value !== range.savedValue)
                page.edited(range.setting, value)
            onMoved: if (!pressed && value !== range.savedValue)
                page.edited(range.setting, value)
        }
        SettingsLabel {
            Layout.preferredWidth: 38
            text: Math.round(range.value) + range.unit
            horizontalAlignment: Text.AlignRight
            color: page.muted
            font.features: { "tnum": 1 }
        }
    }

    component SettingsToggle: C.Switch {
        id: toggle
        property string detail
        property real reserved: 0
        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
        Layout.fillWidth: true
        implicitHeight: Math.max(detail ? 54 : 44, contentItem.implicitHeight + 22)
        leftPadding: 14
        rightPadding: 14
        hoverEnabled: true
        Accessible.description: detail
        contentItem: Item {
            implicitHeight: words.implicitHeight
            SettingsText {
                id: words
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.rightMargin: 52 + toggle.reserved
                anchors.verticalCenter: parent.verticalCenter
                title: toggle.text
                detail: toggle.detail
            }
        }
        background: Rectangle {
            radius: 10
            color: toggle.hovered ? Qt.alpha(page.ink, 0.035) : "transparent"
            border.color: toggle.visualFocus ? page.accent : "transparent"
        }
        SettingsRule {}
        indicator: Rectangle {
            x: toggle.width - width - toggle.rightPadding
            y: (toggle.height - height) / 2
            width: 37
            height: 21
            radius: height / 2
            color: toggle.checked ? Qt.alpha(page.accent, 0.31) : Qt.alpha(page.ink, 0.10)
            border.color: toggle.checked ? Qt.alpha(page.accent, 0.55) : Qt.alpha(page.ink, 0.20)
            Rectangle {
                width: 15
                height: width
                radius: width / 2
                y: 3
                x: toggle.checked ? parent.width - width - 3 : 3
                color: toggle.checked ? page.accent : page.muted
                Behavior on x {
                    enabled: page.motion
                    NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
                }
            }
        }
    }

    RowLayout {
        id: settingsFrame
        anchors.fill: parent
        spacing: 0

        Rectangle {
            visible: !page.compactLayout
            Layout.preferredWidth: 182
            Layout.fillHeight: true
            color: Qt.tint(page.color, Qt.alpha(page.ink, 0.045))
            Rectangle {
                anchors.right: parent.right
                height: parent.height
                width: 1
                color: page.line
            }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 4
                SettingsLabel {
                    text: "Orla"
                    font.pixelSize: 21
                    font.weight: Font.DemiBold
                    Layout.leftMargin: 12
                    Layout.topMargin: 7
                    Layout.bottomMargin: 15
                }
                Repeater {
                    model: page.sections
                    SettingsNavItem {
                        required property int index
                        required property var modelData
                        Layout.fillWidth: true
                        text: modelData.name
                        glyph: modelData.glyph
                        checked: page.section === index
                        onClicked: page.section = index
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: page.compactLayout ? 16 : 24
            Layout.bottomMargin: 0
            spacing: 14

            RowLayout {
                visible: page.compactLayout
                Layout.fillWidth: true
                spacing: 3
                Repeater {
                    model: page.sections
                    SettingsNavItem {
                        required property int index
                        required property var modelData
                        Layout.fillWidth: true
                        text: modelData.name
                        glyph: modelData.glyph
                        checked: page.section === index
                        onClicked: page.section = index
                    }
                }
            }
            GridLayout {
                Layout.leftMargin: 2
                columns: page.compactLayout ? 1 : 2
                columnSpacing: 18
                rowSpacing: 10
                ColumnLayout {
                    spacing: 2
                    SettingsLabel {
                        text: page.sections[page.section].name
                        font.pixelSize: 21
                        font.weight: Font.DemiBold
                    }
                    SettingsNote {
                        text: !page.everywhere ? Tr.t("Only for the dock on %1").arg(page.monitor) : page.sections[page.section].hint
                        font.pixelSize: 13
                    }
                }
                RowLayout {
                    visible: page.monitors.length > 1 && page.section < 4
                    spacing: 4
                    IconButton {
                        visible: enabled || !page.compactLayout
                        opacity: enabled ? 1 : 0
                        enabled: !page.everywhere && page.customized
                        ink: page.ink
                        glyph: "restart"
                        tip: Tr.t("Same as the other monitors")
                        Accessible.name: Tr.t("Use the same settings as the other monitors on %1").arg(page.monitor)
                        onClicked: page.shareAgain()
                    }
                    SegmentedTabs {
                        ink: page.ink
                        tone: page.accent
                        motion: page.motion
                        model: [{id: "", label: Tr.t("All monitors")}, ...page.monitors.map(name => ({id: name, label: name}))]
                        current: page.monitor
                        onPicked: id => page.monitor = id
                    }
                }
            }

            // Stays in view while the settings scroll, so every change shows right away.
            DockSettingsPreview {
                raised: !page.slim && page.cfg.tileFill === "raised"
                visible: page.section < 2
                Layout.fillWidth: true
                Layout.preferredHeight: 150
                dockLayout: page.dockLayout
                finish: page.finish
                position: page.cfg.position || "bottom"
                fillEdge: page.cfg.fillEdge === true && page.stretches
                iconSize: sizeSlider.value
                extraThickness: thicknessSlider.value
                dockDepth: page.cfg.dockDepth === true
                rounding: roundingSlider.value
                indicators: page.cfg.indicators ?? true
                slimIndicatorStyle: page.cfg.slimIndicatorStyle || "line"
                lightMode: page.lightMode
                accent: page.accent
                surface: page.color
                ink: page.themeInk
                classicTranslucent: page.cfg.glass ?? true
                glassTop: page.glassTop
                glassBottom: page.glassBottom
                glassFace: page.glassFace
                glassOutline: page.glassOutline
                glassOpacity: page.glassOpacity
            }

            C.ScrollView {
                id: scroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: availableWidth
                C.ScrollBar.horizontal.policy: C.ScrollBar.AlwaysOff

                ColumnLayout {
                    width: scroll.availableWidth
                    spacing: 0

                    ColumnLayout {
                        visible: page.section === 0
                        Layout.fillWidth: true
                        Layout.bottomMargin: 24
                        spacing: 18
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            GridLayout {
                                Layout.fillWidth: true
                                columns: page.compactLayout ? 4 : 7
                                columnSpacing: 6
                                rowSpacing: 6
                                uniformCellWidths: true
                                Repeater {
                                    model: page.layouts
                                    C.AbstractButton {
                                        id: card
                                        required property var modelData
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        Layout.fillWidth: true
                                        implicitHeight: 74
                                        hoverEnabled: true
                                        checked: page.dockLayout === modelData.id
                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: modelData.name
                                        Accessible.description: modelData.hint
                                        Accessible.checked: checked
                                        onClicked: page.edited("dockLayout", modelData.id)
                                        background: Rectangle {
                                            radius: 9
                                            color: card.checked ? Qt.alpha(page.accent, 0.15) : card.hovered ? Qt.alpha(page.ink, 0.07) : page.panel
                                            border.width: card.visualFocus ? 2 : 1
                                            border.color: card.visualFocus ? page.accent : card.checked ? Qt.alpha(page.accent, 0.6) : page.line
                                        }
                                        contentItem: Item {
                                            LayoutGlyph {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: 7
                                                width: Math.min(implicitWidth, parent.width - 10)
                                                height: width * implicitHeight / implicitWidth
                                                layout: card.modelData.id
                                                ink: card.checked ? page.accent : page.ink
                                                opacity: card.checked || card.hovered ? 1 : 0.7
                                            }
                                            SettingsLabel {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                anchors.bottom: parent.bottom
                                                anchors.bottomMargin: 7
                                                text: card.modelData.name
                                                font.pixelSize: 12
                                                font.weight: card.checked ? Font.DemiBold : Font.Normal
                                            }
                                        }
                                    }
                                }
                            }
                            SettingsNote {
                                Layout.leftMargin: 2
                                text: page.layouts.find(entry => entry.id === page.dockLayout)?.hint ?? ""
                            }
                        }
                        SettingsGroup {
                            title: Tr.t("Place")
                            SettingsChoice {
                                title: Tr.t("Position")
                                detail: Tr.t("The side of the screen the dock sits on.")
                                options: [{id: "left", label: Tr.t("Left")}, {id: "top", label: Tr.t("Top")}, {id: "bottom", label: Tr.t("Bottom")}, {id: "right", label: Tr.t("Right")}]
                                setting: "position"
                                selected: page.cfg.position || "bottom"
                            }
                            SettingsToggle {
                                visible: page.stretches
                                text: Tr.t("Fill screen edge")
                                detail: Tr.t("Stretches the dock from corner to corner.")
                                checked: page.cfg.fillEdge === true
                                onClicked: page.edited("fillEdge", checked)
                            }
                        }
                        SettingsGroup {
                            visible: !page.slim
                            title: Tr.t("Size")
                            SettingsRange {
                                id: sizeSlider
                                title: Tr.t("Icon size")
                                detail: Tr.t("Or drag the divider on the dock itself.")
                                unit: " px"
                                setting: "size"
                                savedValue: page.cfg.size ?? 46
                                fallback: 46
                                from: 24; to: 68; stepSize: 2
                            }
                            SettingsRange {
                                id: thicknessSlider
                                title: Tr.t("Thickness")
                                detail: Tr.t("The room around the icons. At the lowest, the dock is about as thin as they are.")
                                unit: " px"
                                setting: "dockExtraThickness"
                                savedValue: page.dockExtraThickness
                                fallback: 0
                                from: -14; to: 40; stepSize: 1
                            }
                        }
                        SettingsGroup {
                            visible: page.dockLayout === "segments"
                            title: Tr.t("Islands")
                            SettingsRow {
                                title: Tr.t("Split and join")
                                detail: page.arranging ? Tr.t("On the dock, the scissors split an island and the link joins two.") : Tr.t("Shows on the dock where islands can be split and joined.")
                                SettingsAction {
                                    text: page.arranging ? Tr.t("Done") : Tr.t("Arrange")
                                    onClicked: page.requested("arrange")
                                }
                            }
                            SettingsRow {
                                title: Tr.t("Three islands in the center")
                                detail: Tr.t("Goes back to one for the apps, one for the widgets and one for the options.")
                                SettingsAction {
                                    text: Tr.t("Reset")
                                    enabled: !!page.cfg.segmentLayout
                                    Accessible.name: Tr.t("Reset the islands")
                                    onClicked: page.edited("segmentLayout", null)
                                }
                            }
                        }
                        SettingsNote {
                            visible: page.dockLayout === "segments"
                            Layout.leftMargin: 2
                            text: Tr.t("Drag an island by its rim to place it. Drag an item into another island, or to an empty spot for an island of its own. Drag the Applications icon to move the apps together.")
                        }
                        SettingsGroup {
                            visible: !page.slim && page.dockLayout !== "segments"
                            title: Tr.t("Arrangement")
                            SettingsRow {
                                title: Tr.t("Usual order")
                                detail: Tr.t("Apps first, then the widgets and the options, all together.")
                                SettingsAction {
                                    text: Tr.t("Reset")
                                    enabled: !!page.cfg[page.arrangementKey]
                                    Accessible.name: Tr.t("Reset the arrangement")
                                    onClicked: page.edited(page.arrangementKey, null)
                                }
                            }
                        }
                        SettingsNote {
                            visible: !page.slim && page.dockLayout !== "segments"
                            Layout.leftMargin: 2
                            text: page.wholeEdge ? Tr.t("Drag widgets or the options icon to the center or either end of the dock. Drag the Applications icon to move the apps together.")
                                : Tr.t("Drag widgets and the options icon to any place on the dock. Drag the Applications icon to move the apps together.")
                        }
                        SettingsGroup {
                            visible: page.slim
                            title: Tr.t("Arrangement")
                            SettingsRow {
                                title: Tr.t("Arrange like the system bar")
                                detail: Tr.t("Apps and workspaces to one side, the clock in the middle and the rest across.")
                                SettingsAction {
                                    text: Tr.t("Arrange")
                                    enabled: !!page.cfg.slimLayout
                                    Accessible.name: Tr.t("Arrange like the system bar")
                                    onClicked: page.edited("slimLayout", null)
                                }
                            }
                            SettingsRow {
                                title: Tr.t("Gather in the center")
                                detail: Tr.t("Puts everything back together.")
                                SettingsAction {
                                    text: Tr.t("Gather")
                                    Accessible.name: Tr.t("Gather everything in the center")
                                    onClicked: page.edited("slimLayout", {center: []})
                                }
                            }
                        }
                        SettingsNote {
                            visible: page.slim
                            Layout.leftMargin: 2
                            text: Tr.t("Or drag widgets to the center or either end of the dock. Drag the Applications icon to move the apps together.") + "\n" + Tr.t("Slim takes its size from the system bar, so there is no icon size to choose.")
                        }
                    }

                    ColumnLayout {
                        visible: page.section === 1
                        Layout.fillWidth: true
                        Layout.bottomMargin: 24
                        spacing: 18
                        SettingsGroup {
                            visible: page.everywhere
                            title: Tr.t("Colors")
                            SettingsChoice {
                                title: Tr.t("Theme")
                                options: [
                                    {id: "system", label: Tr.t("System"), hint: Tr.t("Follows your Omarchy theme.")},
                                    {id: "light", label: Tr.t("Light"), hint: Tr.t("Always light, whatever the Omarchy theme.")},
                                    {id: "dark", label: Tr.t("Dark"), hint: Tr.t("Always dark, whatever the Omarchy theme.")}
                                ]
                                setting: "appearance"
                                selected: page.cfg.appearance || "system"
                            }
                        }
                        SettingsGroup {
                            visible: page.everywhere
                            SettingsRow {
                                title: Tr.t("Language")
                                detail: Tr.t("What Orla speaks. Some widgets for developers are only in English for now.")
                                SegmentedTabs {
                                    ink: page.ink
                                    tone: page.accent
                                    motion: page.motion
                                    model: [{id: "system", label: Tr.t("System")}, {id: "en", label: "English"}, {id: "pt", label: "Português"}]
                                    current: page.cfg.language || "system"
                                    onPicked: id => page.edited("language", id)
                                }
                            }
                        }
                        SettingsGroup {
                            title: Tr.t("Dock")
                            SettingsRow {
                                visible: !page.supportsFinish
                                title: Tr.t("Finish")
                                detail: page.dockLayout === "islands" ? Tr.t("Islands has no background, so it has no finish.")
                                                                      : Tr.t("%1 always uses the system bar's colors.").arg(page.layoutName)
                            }
                            SettingsChoice {
                                visible: page.supportsFinish
                                title: Tr.t("Finish")
                                options: [
                                    {id: "classic", label: Tr.t("Classic"), hint: Tr.t("Your theme's color with a soft gradient.")},
                                    {id: "glass", label: Tr.t("Glass"), hint: Tr.t("See-through, with the wallpaper behind it.")},
                                    {id: "paper", label: Tr.t("Paper"), hint: Tr.t("One flat, solid color.")},
                                    {id: "neon", label: "Neon", hint: Tr.t("A glowing outline in the accent color.")}
                                ]
                                setting: "dockFinish"
                                selected: page.finish
                            }
                            SettingsRange {
                                id: glassSlider
                                visible: page.glassFinish
                                title: Tr.t("Transparency")
                                detail: Tr.t("How much of the wallpaper shows through.")
                                unit: "%"
                                setting: "glassTransparency"
                                savedValue: page.glassTransparency
                                fallback: 60
                                from: 0; to: 100; stepSize: 1
                            }
                            SettingsToggle {
                                visible: page.supportsFinish && page.finish === "classic"
                                text: Tr.t("Translucent background")
                                detail: Tr.t("Lets a little of the wallpaper through.")
                                checked: page.cfg.glass ?? true
                                onClicked: page.edited("glass", checked)
                            }
                            SettingsToggle {
                                visible: page.adjustableShape
                                text: Tr.t("Depth effect")
                                detail: Tr.t("Gives the dock a visible side, like a solid object.")
                                checked: page.cfg.dockDepth === true
                                onClicked: page.edited("dockDepth", checked)
                            }
                            SettingsChoice {
                                visible: !page.slim
                                title: Tr.t("Icon and widget fill")
                                options: [
                                    {id: "classic", label: Tr.t("Classic"), hint: Tr.t("App icons as they are, widgets on a flat tile.")},
                                    {id: "raised", label: Tr.t("Raised 3D"), hint: Tr.t("Icons and widgets sit on raised tiles.")}
                                ]
                                setting: "tileFill"
                                selected: page.cfg.tileFill || "classic"
                            }
                            SettingsChoice {
                                visible: page.slim
                                title: Tr.t("Window indicator")
                                detail: Tr.t("The mark next to apps that are open.")
                                options: [{id: "line", label: Tr.t("Line")}, {id: "dot", label: Tr.t("Dot")}, {id: "pill", label: Tr.t("Pill")}]
                                setting: "slimIndicatorStyle"
                                selected: page.cfg.slimIndicatorStyle || "line"
                            }
                        }
                        SettingsGroup {
                            title: !page.everywhere ? Tr.t("Corners") : page.adjustableShape ? Tr.t("Corners and panels") : Tr.t("Panels")
                            SettingsRange {
                                id: roundingSlider
                                title: Tr.t("Corner rounding")
                                detail: page.adjustableShape ? Tr.t("For the dock and the panels that open from it.") : Tr.t("For the panels that open from the dock.")
                                unit: " px"
                                setting: "dockRounding"
                                savedValue: page.dockRounding
                                atDefault: !Number.isFinite(page.cfg.dockRounding)
                                from: 0; to: 36; stepSize: 1
                            }
                            SettingsToggle {
                                visible: page.everywhere
                                text: Tr.t("Panels follow the dock's glass")
                                detail: Tr.t("Turn off to give panels a transparency of their own.")
                                checked: page.panelsFollowDock
                                // One key holds both choices: a number is the panels' own transparency, starting from how they look now.
                                onClicked: page.edited("panelGlassTransparency", checked ? null : Math.round(page.panelGlassTransparency))
                            }
                            SettingsRange {
                                id: panelGlassSlider
                                visible: page.everywhere && !page.panelsFollowDock
                                title: Tr.t("Panel transparency")
                                detail: page.blurAvailable ? Tr.t("0% is solid and the easiest to read.")
                                                           : Tr.t("Panels stay solid while background blur is off in Hyprland.")
                                unit: "%"
                                setting: "panelGlassTransparency"
                                savedValue: page.panelGlassTransparency
                                // The way back is to follow the dock again.
                                atDefault: true
                                from: 0; to: 100; stepSize: 1
                            }
                        }
                    }

                    ColumnLayout {
                        visible: page.section === 2
                        Layout.fillWidth: true
                        Layout.bottomMargin: 24
                        spacing: 18
                        SettingsGroup {
                            title: Tr.t("Hiding")
                            SettingsToggle {
                                text: Tr.t("Auto-hide the dock")
                                detail: Tr.t("Slides away, and returns when the pointer touches the screen edge.")
                                checked: page.cfg.auto ?? true
                                onClicked: page.edited("auto", checked)
                            }
                        }
                        SettingsGroup {
                            visible: page.everywhere
                            title: Tr.t("Apps and windows")
                            SettingsToggle {
                                text: Tr.t("Mark open apps")
                                detail: Tr.t("A filled mark under apps with open windows, and a hollow one for minimized windows.")
                                checked: page.cfg.indicators ?? true
                                onClicked: page.edited("indicators", checked)
                            }
                            SettingsToggle {
                                text: Tr.t("Unread notifications")
                                detail: Tr.t("Counts an app's notifications on its icon until you go to the app.")
                                checked: page.cfg.badges ?? true
                                onClicked: page.edited("badges", checked)
                            }
                            SettingsToggle {
                                text: Tr.t("Recently closed apps")
                                detail: Tr.t("Keeps up to three on the dock, so you can reopen them.")
                                checked: page.cfg.recentApps ?? true
                                onClicked: page.edited("recentApps", checked)
                            }
                            SettingsToggle {
                                text: Tr.t("Minimized windows")
                                detail: Tr.t("Shows a thumbnail of each one on the dock. Click it to restore the window.")
                                checked: page.cfg.separateMinimized ?? true
                                onClicked: page.edited("separateMinimized", checked)
                            }
                            SettingsRow {
                                title: Tr.t("Lost a window?")
                                detail: Tr.t("Brings back every minimized window at once.")
                                SettingsAction {
                                    text: Tr.t("Restore all")
                                    Accessible.name: Tr.t("Restore all minimized windows")
                                    onClicked: page.requested("recover")
                                }
                            }
                        }
                        SettingsGroup {
                            visible: page.everywhere || !page.slim
                            title: Tr.t("Animations")
                            SettingsChoice {
                                visible: page.everywhere
                                title: Tr.t("Minimize effect")
                                enabled: page.cfg.reduceMotion !== true
                                opacity: enabled ? 1 : 0.5
                                options: [
                                    {id: "swoop", label: Tr.t("Swoop"), hint: Tr.t("Curves down to its icon, much like Windows.")},
                                    {id: "genie", label: Tr.t("Genie"), hint: Tr.t("Pours into its icon, like on a Mac.")},
                                    {id: "tilt", label: Tr.t("Tilt"), hint: Tr.t("Falls back into depth on its way to its icon.")},
                                    {id: "fade", label: Tr.t("Fade"), hint: Tr.t("Fades out where it is. The quickest.")}
                                ]
                                setting: "windowEffect"
                                selected: page.cfg.windowEffect || "swoop"
                            }
                            SettingsToggle {
                                visible: !page.slim
                                text: Tr.t("Magnify icons")
                                detail: Tr.t("Icons grow under the pointer.")
                                checked: page.cfg.zoom ?? true
                                onClicked: page.edited("zoom", checked)
                            }
                            SettingsToggle {
                                visible: page.everywhere && !page.slim
                                text: Tr.t("Bounce on launch")
                                detail: Tr.t("An icon bounces when you open its app.")
                                checked: page.cfg.launchAnimation ?? true
                                onClicked: page.edited("launchAnimation", checked)
                            }
                            SettingsToggle {
                                visible: page.everywhere
                                text: Tr.t("Reduce motion")
                                detail: Tr.t("Turns off slides, bounces and other transitions.")
                                checked: page.cfg.reduceMotion ?? false
                                onClicked: page.edited("reduceMotion", checked)
                            }
                        }
                    }

                    SettingsGroup {
                        visible: page.section === 3
                        Layout.bottomMargin: 18
                        title: Tr.t("%1 of %2 on the dock").arg(page.enabledWidgets()).arg(page.catalog.count)
                        Repeater {
                            model: page.catalog
                            ColumnLayout {
                                id: settings
                                required property string name
                                required property string description
                                required property string setting
                                required property bool defaultOn
                                required property var options
                                readonly property bool enabledInDock: page.cfg[setting] ?? defaultOn
                                readonly property bool adjustable: enabledInDock && page.everywhere && optionList.count > 0
                                property bool expanded: false
                                Layout.fillWidth: true
                                spacing: 0
                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: main.implicitHeight
                                    SettingsRule { row: settings }
                                    SettingsToggle {
                                        id: main
                                        width: parent.width
                                        text: Tr.t(settings.name)
                                        detail: Tr.t(settings.description)
                                        reserved: settings.adjustable ? more.width + 8 : 0
                                        checked: settings.enabledInDock
                                        onClicked: page.edited(settings.setting, checked)
                                    }
                                    IconButton {
                                        id: more
                                        visible: settings.adjustable
                                        anchors.right: parent.right
                                        anchors.rightMargin: 61
                                        anchors.verticalCenter: parent.verticalCenter
                                        ink: page.ink
                                        glyph: settings.expanded ? "chevron-down" : "chevron"
                                        label: Tr.t("Options")
                                        Accessible.name: Tr.t("%1 options").arg(main.text)
                                        onClicked: settings.expanded = !settings.expanded
                                    }
                                }
                                ColumnLayout {
                                    visible: settings.adjustable && settings.expanded
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 18
                                    Layout.bottomMargin: 6
                                    spacing: 0
                                    Repeater {
                                        id: optionList
                                        model: settings.options
                                        SettingsToggle {
                                            required property string label
                                            required property string key
                                            required property bool defaultOn
                                            text: Tr.t(label)
                                            checked: page.cfg[key] ?? defaultOn
                                            onClicked: page.edited(key, checked)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    SettingsGroup {
                        visible: page.section === 3 && page.everywhere
                        Layout.bottomMargin: 24
                        title: Tr.t("Your own")
                        SettingsRow {
                            title: Tr.t("Local widgets")
                            detail: Tr.t("Put a widget's folder here and it joins the list above. Only add widgets you trust.")
                            SettingsAction {
                                text: Tr.t("Open folder")
                                Accessible.name: Tr.t("Open the local widgets folder")
                                onClicked: page.requested("local-widgets")
                            }
                        }
                    }

                    ColumnLayout {
                        visible: page.section === 4
                        Layout.fillWidth: true
                        Layout.bottomMargin: 24
                        spacing: 18
                        SettingsGroup {
                            SettingsToggle {
                                text: Tr.t("Show folders on the dock")
                                detail: Tr.t("Click a folder there to see its files in a stack.")
                                checked: page.cfg.stacks ?? true
                                onClicked: page.edited("stacks", checked)
                            }
                        }
                        SettingsGroup {
                            title: Tr.t("Your folders")
                            enabled: page.cfg.stacks ?? true
                            opacity: enabled ? 1 : 0.5
                            Repeater {
                                model: page.cfg.folders || []
                                Item {
                                    id: folder
                                    required property string modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 54
                                    SettingsRule {}
                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 14
                                        anchors.rightMargin: 10
                                        spacing: 11
                                        Image {
                                            Layout.preferredWidth: 22
                                            Layout.preferredHeight: 22
                                            sourceSize: Qt.size(44, 44)
                                            source: Quickshell.iconPath("folder", true)
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            SettingsLabel {
                                                text: folder.modelData === "/" ? "/" : folder.modelData.split("/").filter(Boolean).pop() || folder.modelData
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                font.weight: Font.Medium
                                            }
                                            SettingsNote {
                                                text: folder.modelData
                                                wrapMode: Text.NoWrap
                                                elide: Text.ElideMiddle
                                            }
                                        }
                                        IconButton {
                                            ink: page.ink
                                            glyph: "close"
                                            tip: Tr.t("Take off the dock")
                                            Accessible.name: Tr.t("Remove %1 from the dock").arg(folder.modelData)
                                            onClicked: page.edited("folders", page.cfg.folders.filter(path => path !== folder.modelData))
                                        }
                                    }
                                }
                            }
                            SettingsRow {
                                title: page.cfg.folders?.length ? Tr.t("Add another") : Tr.t("No folders yet")
                                detail: page.cfg.folders?.length ? Tr.t("It also stays where it is on your disk.") : Tr.t("Add one to open its files from the dock.")
                                SettingsAction {
                                    text: Tr.t("Add folder…")
                                    onClicked: page.requested("folder")
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        visible: page.section === 5
                        Layout.fillWidth: true
                        Layout.bottomMargin: 24
                        spacing: 18
                        SettingsGroup {
                            title: Tr.t("Your profiles")
                            Repeater {
                                model: page.profiles
                                SettingsRow {
                                    id: profile
                                    required property var modelData
                                    title: modelData.name
                                    detail: modelData.current ? Tr.t("In use") : ""
                                    SettingsAction {
                                        visible: !profile.modelData.current
                                        text: Tr.t("Use")
                                        Accessible.name: Tr.t("Use the profile %1").arg(profile.modelData.name)
                                        onClicked: page.profileRequested("use", profile.modelData.name)
                                    }
                                    SettingsAction {
                                        visible: !profile.modelData.current
                                        text: Tr.t("Update")
                                        Accessible.name: Tr.t("Save the dock as it is now to %1").arg(profile.modelData.name)
                                        onClicked: page.profileRequested("save", profile.modelData.name)
                                    }
                                    IconButton {
                                        ink: page.ink
                                        glyph: "trash"
                                        tip: Tr.t("Delete")
                                        Accessible.name: Tr.t("Delete the profile %1").arg(profile.modelData.name)
                                        onClicked: page.profileRequested("delete", profile.modelData.name)
                                    }
                                }
                            }
                            SettingsRow {
                                title: page.profiles.length ? Tr.t("Save as another") : Tr.t("No profiles yet")
                                detail: Tr.t("Layout, apps, widgets and folders, on every monitor.")
                                C.TextField {
                                    id: profileName
                                    readonly property bool taken: page.profiles.some(entry => entry.name === text.trim())
                                    function submit() {
                                        if (!text.trim() || taken) return;
                                        page.profileRequested("save", text.trim());
                                        clear();
                                    }
                                    Layout.fillWidth: page.compactLayout
                                    Layout.preferredWidth: 170
                                    implicitHeight: 32
                                    leftPadding: 10
                                    maximumLength: 40
                                    validator: RegularExpressionValidator { regularExpression: /[^\/\\.][^\/\\]*/ }
                                    placeholderText: Tr.t("Name")
                                    placeholderTextColor: page.muted
                                    color: page.ink
                                    selectionColor: Qt.alpha(page.accent, 0.4)
                                    font.pixelSize: 13
                                    selectByMouse: true
                                    Accessible.name: Tr.t("Name of the new profile")
                                    onAccepted: submit()
                                    background: Rectangle {
                                        radius: 7
                                        color: Qt.alpha(page.ink, 0.055)
                                        border.color: profileName.activeFocus ? page.accent : page.line
                                    }
                                }
                                SettingsAction {
                                    text: Tr.t("Save")
                                    enabled: !!profileName.text.trim() && !profileName.taken
                                    Accessible.name: Tr.t("Save a new profile")
                                    onClicked: profileName.submit()
                                }
                            }
                        }
                        SettingsGroup {
                            title: Tr.t("Backup")
                            SettingsRow {
                                title: Tr.t("Save to a file")
                                detail: Tr.t("Your settings, profiles and local widgets. Notes, tokens and VPN addresses stay out.")
                                SettingsAction {
                                    text: Tr.t("Save…")
                                    Accessible.name: Tr.t("Save a backup to a file")
                                    onClicked: page.requested("export")
                                }
                            }
                            SettingsRow {
                                title: Tr.t("Restore from a file")
                                detail: Tr.t("Replaces how the dock is set up now.")
                                SettingsAction {
                                    text: Tr.t("Restore…")
                                    Accessible.name: Tr.t("Restore a backup from a file")
                                    onClicked: page.requested("import")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
