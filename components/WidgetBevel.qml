import QtQuick
import QtQuick.Shapes

// The raised finish of a tile: a matte face inside a thin rim that catches the light at two opposite corners.
Shape {
    id: finish
    readonly property Rectangle face: parent as Rectangle
    // Keep the tile's hue, including any active or hover tint.
    readonly property color base: face.color
    readonly property bool light: base.hslLightness > 0.5
    required property color ink
    // On a dark tile the glint lights the outline itself. A light tile needs its outline to stand out from the dock,
    // and an open or focused one shows it in the accent, so there the glint runs just inside.
    readonly property real inset: light || face.border.width > 1 ? face.border.width : 0
    readonly property real corner: Math.max(0, face.radius - inset)
    readonly property color glint: light ? "white" : ink
    // Off for a tile with a gradient of its own, like a usage meter, so it keeps its colors.
    property bool matte: true
    readonly property real wash: !matte ? 0 : light ? 0.5 : 0.07
    anchors.fill: parent
    anchors.margins: inset
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeWidth: -1
        fillGradient: LinearGradient {
            x1: 0; y1: 0
            x2: 0; y2: finish.height
            GradientStop { position: 0; color: Qt.alpha(finish.glint, finish.wash) }
            GradientStop { position: 1; color: Qt.alpha(finish.glint, finish.wash * 0.5) }
        }
        PathRectangle { width: finish.width; height: finish.height; radius: finish.corner }
    }

    ShapePath {
        strokeWidth: -1
        fillRule: ShapePath.OddEvenFill
        fillGradient: LinearGradient {
            x1: 0; y1: 0
            x2: finish.width; y2: finish.height
            GradientStop { position: 0; color: Qt.alpha(finish.glint, finish.light ? 1 : 0.42) }
            GradientStop { position: 0.35; color: Qt.alpha(finish.glint, finish.light ? 0.35 : 0.04) }
            GradientStop { position: 0.65; color: Qt.alpha(finish.glint, finish.light ? 0.35 : 0.04) }
            GradientStop { position: 1; color: Qt.alpha(finish.glint, finish.light ? 1 : 0.36) }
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
