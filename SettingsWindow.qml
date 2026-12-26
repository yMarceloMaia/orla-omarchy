import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import Quickshell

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

    title: "Orla · Settings"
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
    readonly property var sections: [
        {name: "Appearance", hint: "Layout, finish and motion"},
        {name: "Windows", hint: "Visibility and minimized apps"},
        {name: "Widgets", hint: "Choose what appears on the dock"},
        {name: "Folders", hint: "Keep frequently used folders nearby"}
    ]
    property int section: 0
    onSectionChanged: if (scroll?.contentItem) scroll.contentItem.contentY = 0

    component SettingsLabel: C.Label {
        property bool heading: false
        color: page.ink
        textFormat: Text.PlainText
        Layout.fillWidth: heading
        font.pixelSize: heading ? 15 : 13
        font.weight: heading ? Font.DemiBold : Font.Normal
    }

    component SettingsDivider: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: page.line
    }

    component SettingsAction: C.Button {
        id: button
        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
        implicitHeight: 35
        leftPadding: 11
        rightPadding: 11
        hoverEnabled: true
        contentItem: SettingsLabel {
            text: button.text
            font.weight: button.checked ? Font.DemiBold : Font.Normal
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 7
            color: button.checked ? Qt.alpha(page.accent, 0.17) : Qt.alpha(page.ink, button.hovered ? 0.11 : 0.055)
            border.color: button.visualFocus ? page.accent : button.checked ? Qt.alpha(page.accent, 0.52) : page.line
        }
    }

    component SettingsNavItem: C.Button {
        id: item
        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
        hoverEnabled: true
        leftPadding: page.compactLayout ? 6 : 15
        rightPadding: page.compactLayout ? 6 : 12
        implicitHeight: 40
        contentItem: SettingsLabel {
            text: item.text
            horizontalAlignment: page.compactLayout ? Text.AlignHCenter : Text.AlignLeft
            verticalAlignment: Text.AlignVCenter
            font.weight: item.checked ? Font.DemiBold : Font.Medium
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 8
            color: item.checked ? Qt.alpha(page.accent, 0.15) : item.hovered ? Qt.alpha(page.ink, 0.06) : "transparent"
            border.color: item.visualFocus ? page.accent : "transparent"
            Rectangle {
                visible: item.checked
                x: page.compactLayout ? (parent.width - width) / 2 : 0
                y: page.compactLayout ? parent.height - height : 9
                width: page.compactLayout ? 22 : 3
                height: page.compactLayout ? 2 : parent.height - 18
                radius: 2
                color: page.accent
            }
        }
    }

    component SettingsChoices: RowLayout {
        id: choices
        required property var options
        required property string setting
        required property string selected
        Layout.fillWidth: true
        spacing: 5
        Repeater {
            model: choices.options
            SettingsAction {
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                leftPadding: 4
                rightPadding: 4
                text: modelData[1]
                checked: choices.selected === modelData[0]
                onClicked: page.edited(choices.setting, modelData[0])
            }
        }
    }

    component SettingsRange: ColumnLayout {
        id: range
        required property string label
        required property string unit
        required property string setting
        required property real savedValue
        property bool canReset: false
        property alias from: slider.from
        property alias to: slider.to
        property alias stepSize: slider.stepSize
        readonly property real value: slider.value
        Layout.fillWidth: true
        spacing: 1
        RowLayout {
            Layout.fillWidth: true
            SettingsLabel { text: range.label; Layout.fillWidth: true }
            SettingsLabel { text: Math.round(range.value) + range.unit; color: page.muted }
            SettingsAction {
                visible: range.canReset
                text: "Use default"
                implicitHeight: 27
                Accessible.name: "Use default for " + range.label
                onClicked: page.edited(range.setting, null)
            }
        }
        C.Slider {
            id: slider
            Layout.fillWidth: true
            implicitHeight: 29
            Accessible.name: range.label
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
    }

    component SettingsToggle: C.Switch {
        id: toggle
        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
        Layout.fillWidth: true
        implicitHeight: 43
        leftPadding: 10
        rightPadding: 10
        hoverEnabled: true
        contentItem: SettingsLabel {
            text: toggle.text
            rightPadding: 48
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.WordWrap
        }
        background: Rectangle {
            radius: 7
            color: toggle.hovered ? Qt.alpha(page.ink, 0.05) : "transparent"
            border.color: toggle.visualFocus ? page.accent : "transparent"
        }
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
                spacing: 5
                SettingsLabel {
                    text: "Orla"
                    font.pixelSize: 23
                    font.weight: Font.DemiBold
                    Layout.leftMargin: 12
                    Layout.topMargin: 7
                    Layout.bottomMargin: 17
                }
                Repeater {
                    model: page.sections
                    SettingsNavItem {
                        required property int index
                        required property var modelData
                        Layout.fillWidth: true
                        text: modelData.name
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
            Layout.margins: page.compactLayout ? 16 : 25
            spacing: 12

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
                        Layout.preferredWidth: 1
                        text: modelData.name
                        checked: page.section === index
                        onClicked: page.section = index
                    }
                }
            }
            ColumnLayout {
                spacing: 3
                Layout.bottomMargin: 2
                SettingsLabel {
                    text: page.sections[page.section].name
                    font.pixelSize: 26
                    font.weight: Font.DemiBold
                }
                SettingsLabel {
                    text: page.sections[page.section].hint
                    color: page.muted
                }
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
                    spacing: 13

                    DockSettingsPreview {
                        raised: !page.slim && page.cfg.tileFill === "raised"
                        visible: page.section === 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: page.compactLayout ? 145 : 170
                        dockLayout: page.dockLayout
                        finish: page.finish
                        position: page.cfg.position || "bottom"
                        fillEdge: page.cfg.fillEdge === true && page.adjustableShape && page.dockLayout !== "segments"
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

                    ColumnLayout {
                        visible: page.section === 0
                        Layout.fillWidth: true
                        spacing: 12
                        GridLayout {
                            Layout.fillWidth: true
                            columns: page.compactLayout ? 1 : 2
                            columnSpacing: 16
                            rowSpacing: 10
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                Layout.columnSpan: page.compactLayout ? 1 : 2
                                SettingsLabel { heading: true; text: "Layout" }
                                SettingsChoices {
                                    options: [["bar", "Bar"], ["islands", "Islands"], ["segments", "Segments"], ["shelf", "3D Shelf"], ["notch", "Notch"], ["omarchy", "Omarchy"], ["slim", "Slim"]]
                                    setting: "dockLayout"
                                    selected: page.dockLayout
                                }
                            }
                            ColumnLayout {
                                visible: page.supportsFinish
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                SettingsLabel { heading: true; text: "Finish" }
                                SettingsChoices {
                                    options: [["classic", "Classic"], ["glass", "Glass"], ["paper", "Paper"], ["neon", "Neon"]]
                                    setting: "dockFinish"
                                    selected: page.finish
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                SettingsLabel { heading: true; text: "Position" }
                                SettingsChoices {
                                    options: [["left", "Left"], ["top", "Top"], ["bottom", "Bottom"], ["right", "Right"]]
                                    setting: "position"
                                    selected: page.cfg.position || "bottom"
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                SettingsLabel { heading: true; text: "Theme" }
                                SettingsChoices {
                                    options: [["system", "System"], ["light", "Light"], ["dark", "Dark"]]
                                    setting: "appearance"
                                    selected: page.cfg.appearance || "system"
                                }
                            }
                        }
                        SettingsDivider {}
                        SettingsToggle {
                            visible: page.adjustableShape && page.dockLayout !== "segments"
                            text: "Fill screen edge"
                            checked: page.cfg.fillEdge === true
                            onClicked: page.edited("fillEdge", checked)
                        }
                        SettingsLabel { visible: page.slim; heading: true; text: "Window indicator" }
                        SettingsChoices {
                            visible: page.slim
                            options: [["line", "Line"], ["dot", "Dot"], ["pill", "Pill"]]
                            setting: "slimIndicatorStyle"
                            selected: page.cfg.slimIndicatorStyle || "line"
                        }
                        SettingsLabel { visible: !page.slim; heading: true; text: "Icon and widget fill" }
                        SettingsChoices {
                            options: [["classic", "Classic"], ["raised", "Raised 3D"]]
                            visible: !page.slim
                            setting: "tileFill"
                            selected: page.cfg.tileFill || "classic"
                        }
                        SettingsRange {
                            visible: !page.slim
                            id: sizeSlider
                            label: "Icon size"
                            unit: " px"
                            setting: "size"
                            savedValue: page.cfg.size ?? 46
                            from: 30; to: 68; stepSize: 2
                        }
                        SettingsRange {
                            visible: !page.slim
                            id: thicknessSlider
                            label: page.cfg.position === "left" || page.cfg.position === "right" ? "Extra dock width" : "Extra dock height"
                            unit: " px"
                            setting: "dockExtraThickness"
                            savedValue: page.dockExtraThickness
                            from: 0; to: 40; stepSize: 1
                        }
                        SettingsRange {
                            id: roundingSlider
                            label: !page.adjustableShape ? "Widget panel rounding" : "Corner rounding"
                            unit: " px"
                            setting: "dockRounding"
                            savedValue: page.dockRounding
                            canReset: Number.isFinite(page.cfg.dockRounding)
                            from: 0; to: 36; stepSize: 1
                        }
                        SettingsRange {
                            id: glassSlider
                            visible: page.glassFinish
                            label: "Glass transparency"
                            unit: "%"
                            setting: "glassTransparency"
                            savedValue: page.glassTransparency
                            from: 0; to: 100; stepSize: 1
                        }
                        SettingsToggle {
                            visible: page.adjustableShape
                            text: "Depth effect"
                            checked: page.cfg.dockDepth === true
                            onClicked: page.edited("dockDepth", checked)
                        }
                        SettingsToggle {
                            visible: page.supportsFinish && page.finish === "classic"
                            text: "Translucent background"
                            checked: page.cfg.glass ?? true
                            onClicked: page.edited("glass", checked)
                        }
                        SettingsToggle {
                            text: "Panels follow the dock's glass"
                            checked: page.panelsFollowDock
                            // One key holds both choices: a number is the panels' own transparency, starting from how they look now.
                            onClicked: page.edited("panelGlassTransparency", checked ? null : Math.round(page.panelGlassTransparency))
                        }
                        SettingsRange {
                            id: panelGlassSlider
                            visible: !page.panelsFollowDock
                            label: "Panel transparency"
                            unit: "%"
                            setting: "panelGlassTransparency"
                            savedValue: page.panelGlassTransparency
                            from: 0; to: 100; stepSize: 1
                        }
                        SettingsLabel {
                            visible: !page.blurAvailable && !page.panelsFollowDock
                            Layout.fillWidth: true
                            text: "Panels stay solid while background blur is off in Hyprland."
                            color: page.muted
                            wrapMode: Text.WordWrap
                        }
                        SettingsDivider {}
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            SettingsToggle {
                                visible: !page.slim
                                text: "Magnify icons on hover"
                                checked: page.cfg.zoom ?? true
                                onClicked: page.edited("zoom", checked)
                            }
                            SettingsToggle {
                                visible: !page.slim
                                text: "Animate app launches"
                                checked: page.cfg.launchAnimation ?? true
                                onClicked: page.edited("launchAnimation", checked)
                            }
                            SettingsToggle {
                                text: "Reduce motion"
                                checked: page.cfg.reduceMotion ?? false
                                onClicked: page.edited("reduceMotion", checked)
                            }
                        }
                    }

                    ColumnLayout {
                        visible: page.section === 1
                        Layout.fillWidth: true
                        spacing: 3
                        SettingsToggle {
                            text: "Auto-hide the dock"
                            checked: page.cfg.auto ?? true
                            onClicked: page.edited("auto", checked)
                        }
                        SettingsToggle {
                            text: "Show app window indicators"
                            checked: page.cfg.indicators ?? true
                            onClicked: page.edited("indicators", checked)
                        }
                        SettingsToggle {
                            text: "Show recently closed apps"
                            checked: page.cfg.recentApps ?? true
                            onClicked: page.edited("recentApps", checked)
                        }
                        SettingsToggle {
                            text: "Show minimized windows in the dock"
                            checked: page.cfg.separateMinimized ?? true
                            onClicked: page.edited("separateMinimized", checked)
                        }
                        SettingsDivider { Layout.topMargin: 10; Layout.bottomMargin: 10 }
                        SettingsAction {
                            text: "Restore all minimized windows"
                            onClicked: page.requested("recover")
                        }
                    }

                    ColumnLayout {
                        visible: page.section === 2
                        Layout.fillWidth: true
                        spacing: 3
                        Repeater {
                            model: page.catalog
                            ColumnLayout {
                                id: settings
                                required property int index
                                required property string name
                                required property string setting
                                required property bool defaultOn
                                required property var options
                                readonly property bool enabledInDock: page.cfg[setting] ?? defaultOn
                                Layout.fillWidth: true
                                spacing: 1
                                SettingsDivider { visible: settings.index > 0 }
                                SettingsToggle {
                                    text: settings.name
                                    checked: settings.enabledInDock
                                    onClicked: page.edited(settings.setting, checked)
                                }
                                Repeater {
                                    model: settings.options
                                    SettingsToggle {
                                        required property string label
                                        required property string key
                                        required property bool defaultOn
                                        visible: settings.enabledInDock
                                        Layout.leftMargin: 18
                                        text: label
                                        checked: page.cfg[key] ?? defaultOn
                                        onClicked: page.edited(key, checked)
                                    }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        visible: page.section === 3
                        Layout.fillWidth: true
                        spacing: 6
                        SettingsToggle {
                            text: "Show folders as stacks"
                            checked: page.cfg.stacks ?? true
                            onClicked: page.edited("stacks", checked)
                        }
                        SettingsDivider { Layout.bottomMargin: 6 }
                        RowLayout {
                            Layout.fillWidth: true
                            SettingsLabel { heading: true; text: "Quick-access folders" }
                            SettingsAction {
                                text: "Add folder…"
                                onClicked: page.requested("folder")
                            }
                        }
                        SettingsLabel {
                            visible: !page.cfg.folders?.length
                            text: "No quick-access folders"
                            color: page.muted
                        }
                        Repeater {
                            model: page.cfg.folders || []
                            RowLayout {
                                id: folder
                                required property string modelData
                                Layout.fillWidth: true
                                Image {
                                    Layout.preferredWidth: 19
                                    Layout.preferredHeight: 19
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
                                    SettingsLabel {
                                        text: folder.modelData
                                        Layout.fillWidth: true
                                        elide: Text.ElideMiddle
                                        color: page.muted
                                        font.pixelSize: 11
                                    }
                                }
                                SettingsAction {
                                    text: "Remove"
                                    Accessible.name: "Remove " + folder.modelData
                                    onClicked: page.edited("folders", page.cfg.folders.filter(path => path !== folder.modelData))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
