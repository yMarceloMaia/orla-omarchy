import QtQuick
import QtQuick.Shapes

Shape {
    id: finish
    anchors.fill: parent
    anchors.margins: 1
    readonly property Rectangle face: parent as Rectangle
    readonly property real corner: Math.max(0, face.radius - 1)
    required property color ink
    // Keep the tile's hue, including any active or hover tint.
    readonly property color base: face.color
    readonly property bool light: base.hslLightness > 0.5
    readonly property color highlight: light ? Qt.lighter(base, 1.22) : ink
    readonly property color shade: light ? ink : Qt.darker(base, 2.2)
    preferredRendererType: Shape.CurveRenderer

    // A broad reflection across the face keeps small text and graphs legible.
    ShapePath {
        strokeWidth: -1
        fillGradient: LinearGradient {
            x1: finish.width * 0.22; y1: 0
            x2: x1 + finish.height * 0.32; y2: finish.height
            GradientStop { position: 0; color: Qt.alpha(finish.highlight, 0.16) }
            GradientStop { position: 0.55; color: Qt.alpha(finish.highlight, 0.05) }
            GradientStop { position: 1; color: Qt.alpha(finish.shade, 0.32) }
        }
        PathRectangle { width: finish.width; height: finish.height; radius: finish.corner }
    }

    // Only the narrow lip catches the direct light from the upper left.
    ShapePath {
        strokeWidth: -1
        fillRule: ShapePath.OddEvenFill
        fillGradient: LinearGradient {
            x1: finish.width * 0.40; y1: 0
            x2: x1 + finish.height * 0.24; y2: finish.height
            GradientStop { position: 0; color: Qt.alpha(finish.highlight, 0.48) }
            GradientStop { position: 0.38; color: Qt.alpha(finish.highlight, 0.16) }
            GradientStop { position: 0.72; color: Qt.alpha(finish.shade, 0.09) }
            GradientStop { position: 1; color: Qt.alpha(finish.shade, 0.38) }
        }
        PathRectangle { width: finish.width; height: finish.height; radius: finish.corner }
        PathRectangle {
            x: 1; y: 1
            width: Math.max(0, finish.width - 2)
            height: Math.max(0, finish.height - 2)
            radius: Math.max(0, finish.corner - 1)
        }
    }
}
