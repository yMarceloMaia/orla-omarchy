import QtQuick
import qs.Commons as Commons
import Quickshell
import "components"

Rectangle {
    id: preview

    required property string dockLayout
    required property bool raised
    required property string finish
    required property string position
    required property bool fillEdge
    required property int iconSize
    required property int extraThickness
    required property bool dockDepth
    required property real rounding
    property string slimIndicatorStyle: "line"
    required property bool indicators
    required property bool lightMode
    required property color accent
    required property color surface
    required property color ink
    required property bool classicTranslucent
    required property color glassTop
    required property color glassBottom
    required property color glassFace
    required property color glassOutline
    required property real glassOpacity

    readonly property bool vertical: position === "left" || position === "right"
    readonly property bool leftEdge: position === "left"
    readonly property bool topEdge: position === "top"
    readonly property bool slim: dockLayout === "slim"
    readonly property bool omarchyLayout: slim || dockLayout === "omarchy"
    readonly property bool notch: dockLayout === "notch"
    readonly property bool bar: dockLayout === "bar"
    readonly property bool segments: dockLayout === "segments"
    // Room between the last two icons, where one capsule ends and the next begins.
    readonly property int segmentBreak: segments ? 22 - icons.spacing : 0
    readonly property bool glass: finish === "glass"
    readonly property bool paper: finish === "paper"
    readonly property bool neon: finish === "neon"
    readonly property color base: paper ? (lightMode ? "#f1efe9" : "#34343a") : neon && !lightMode ? "#181b27" : surface
    readonly property color edgeColor: glass ? glassOutline : neon ? (lightMode ? accent : Qt.lighter(accent, 1.35)) : Qt.alpha(ink, paper ? 0.24 : 0.32)
    readonly property color rear: glass ? glassTop : paper ? base : Qt.tint(base, Qt.alpha(neon ? edgeColor : ink, 0.12))
    readonly property color front: glass ? glassBottom : paper ? base : Qt.tint(base, Qt.alpha("black", 0.11))
    readonly property real fillOpacity: glass ? glassOpacity : finish === "classic" && classicTranslucent ? 0.83 : 1
    // Use one scale for the icons, the visible padding and the shelf depth.
    readonly property real previewScale: vertical ? 0.37 : 0.68
    readonly property int iconEdge: slim ? (vertical ? 14 : 18) : Math.round(iconSize * previewScale)
    readonly property int basePadding: notch ? 22 : 16

    Accessible.name: Tr.t("Live dock preview")
    radius: 12
    clip: true
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: preview.lightMode ? "#becfdb" : "#222f3e" }
        GradientStop { position: 1; color: Qt.tint(preview.lightMode ? "#b7bdcb" : "#292d42", Qt.alpha(preview.accent, 0.13)) }
    }

    // Offset the bands behind the dock so changes in transparency stay visible.
    Rectangle {
        width: parent.width * 1.25
        height: parent.height * 0.74
        x: -parent.width * 0.12
        y: parent.height * 0.36
        rotation: -12
        radius: 40
        color: Qt.alpha(preview.lightMode ? "#f2f6fc" : "#92c2d0", preview.lightMode ? 0.34 : 0.13)
    }
    Rectangle {
        width: parent.width * 1.12
        height: parent.height * 0.65
        x: parent.width * 0.16
        y: parent.height * 0.46
        rotation: -15
        radius: 40
        color: Qt.alpha(preview.lightMode ? "#566a96" : "#0d1629", preview.lightMode ? 0.16 : 0.28)
    }

    Text {
        // On the side the dock leaves free.
        y: preview.topEdge ? parent.height - height - 13 : 13
        anchors.horizontalCenter: parent.horizontalCenter
        text: Tr.t("Live preview")
        font.pixelSize: 11
        font.weight: Font.Medium
        color: preview.lightMode ? "#354052" : "#d8e1ef"
    }

    Item {
        id: dock
        readonly property int longEdge: preview.omarchyLayout || preview.notch ? (preview.vertical ? preview.height : preview.width) : preview.fillEdge
            ? (preview.vertical ? preview.height : preview.width) - 24
            : icons.implicitWidth + 16 + preview.segmentBreak
        readonly property int shortEdge: preview.slim ? preview.iconEdge + 6 : preview.iconEdge + Math.round((preview.basePadding + preview.extraThickness) * preview.previewScale)
        width: preview.vertical ? shortEdge : longEdge
        height: preview.vertical ? longEdge : shortEdge
        readonly property int margin: preview.omarchyLayout || preview.notch ? 0 : 12
        x: !preview.vertical ? (preview.width - width) / 2 : preview.leftEdge ? margin : preview.width - width - margin
        y: preview.vertical ? (preview.height - height) / 2 : preview.topEdge ? margin : preview.height - height - margin

        Rectangle {
            anchors.fill: parent
            visible: preview.omarchyLayout
            color: Commons.Color.bar.background
        }
        Component {
            id: barSurface
            Rectangle {
                radius: Math.min(preview.rounding * preview.previewScale, width / 2, height / 2)
                opacity: preview.fillOpacity
                border.color: preview.dockDepth && !preview.neon ? Qt.alpha(preview.ink, 0.16) : preview.edgeColor
                gradient: Gradient {
                    orientation: preview.vertical ? Gradient.Horizontal : Gradient.Vertical
                    GradientStop { position: 0; color: preview.rear }
                    GradientStop { position: 1; color: preview.front }
                }
                DockSide {
                    visible: preview.dockDepth
                    vertical: preview.vertical
                    leftEdge: preview.leftEdge
                    topEdge: preview.topEdge
                    radius: parent.radius
                    color: Qt.darker(preview.base, 1.45)
                }
            }
        }
        Repeater {
            model: preview.bar ? 1 : preview.segments ? 2 : 0
            Loader {
                required property int index
                readonly property int tail: preview.iconEdge + 16
                readonly property int length: !preview.segments ? dock.longEdge : index ? tail : dock.longEdge - tail - 6
                readonly property int start: index ? dock.longEdge - tail : 0
                x: preview.vertical ? 0 : start
                y: preview.vertical ? start : 0
                width: preview.vertical ? dock.width : length
                height: preview.vertical ? length : dock.height
                sourceComponent: barSurface
            }
        }

        Loader {
            anchors.fill: parent
            active: preview.visible && preview.dockLayout === "shelf"
            sourceComponent: DockShelf {
                vertical: preview.vertical
                leftEdge: preview.leftEdge
                topEdge: preview.topEdge
                depth: Math.round(Math.max(12, 21 + preview.extraThickness) * preview.previewScale)
                raisedEdge: preview.dockDepth
                rounding: preview.rounding
                neon: preview.neon
                light: preview.lightMode
                opacity: preview.fillOpacity
                rearColor: preview.rear
                frontColor: preview.front
                faceColor: preview.glass ? preview.glassFace : Qt.darker(preview.base, 1.28)
                edgeColor: preview.edgeColor
            }
        }

        Loader {
            anchors.fill: parent
            active: preview.visible && preview.notch
            sourceComponent: DockNotch {
                horizontal: preview.vertical
                colors: [preview.rear, preview.front]
                opacity: preview.fillOpacity
                vertical: preview.vertical
                leftEdge: preview.leftEdge
                topEdge: preview.topEdge
                contentLength: icons.implicitWidth + 8
            }
        }

        Row {
            id: icons
            anchors.centerIn: parent
            anchors.verticalCenterOffset: preview.dockLayout === "shelf" && !preview.vertical ? (preview.topEdge ? 2 : -2) : 0
            rotation: preview.vertical ? 90 : 0
            spacing: preview.vertical ? 4 : 7
            Item {
                visible: preview.omarchyLayout
                width: preview.iconEdge
                height: width
                rotation: preview.vertical ? -90 : 0
                OmarchyLauncher {}
            }
            Repeater {
                model: ["system-file-manager", "utilities-terminal", "folder", "preferences-system"]
                delegate: Item {
                    id: icon
                    required property int index
                    required property string modelData
                    // One app with a window open and one with its window minimized.
                    readonly property bool resting: preview.indicators && index === 2
                    width: preview.iconEdge
                    height: width
                    rotation: preview.vertical ? -90 : 0
                    // Moves along the row, which is turned as a whole on the side edges.
                    transform: Translate { x: preview.segmentBreak / 2 * (icon.index === 3 ? 1 : -1) }
                    TileRelief {
                        anchors.fill: parent
                        visible: preview.raised
                        surface: preview.surface
                        ink: preview.ink
                    }
                    Image {
                        anchors.fill: parent
                        anchors.margins: preview.raised ? Math.round(icon.width * 0.08) : 0
                        opacity: icon.resting ? 0.5 : 1
                        scale: icon.resting ? 0.86 : 1
                        source: Quickshell.iconPath(icon.modelData, true)
                        sourceSize: Qt.size(64, 64)
                        fillMode: Image.PreserveAspectFit
                    }
                    WindowMarks {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.bottom
                        anchors.topMargin: 2
                        visible: !preview.omarchyLayout && preview.indicators
                        open: icon.index === 1
                        minimized: icon.resting
                        length: 8
                        ink: !preview.lightMode ? "#f1f4fb" : "#313b4c"
                    }
                    OmarchyIndicator {
                        position: preview.position
                        focused: icon.index === 1
                        slim: preview.slim
                        indicatorStyle: preview.slimIndicatorStyle
                        visible: preview.omarchyLayout && (focused || (preview.indicators && (icon.index === 0 || icon.resting)))
                        resting: icon.resting
                    }
                }
            }
        }
    }
}
