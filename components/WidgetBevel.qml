import QtQuick
import QtQuick.Shapes

Shape {
    id: finish
    anchors.fill: parent
    anchors.margins: 1
    readonly property real corner: Math.max(0, parent.radius - 1)
    preferredRendererType: Shape.CurveRenderer

    // A broad reflection across the face keeps small text and graphs legible.
    ShapePath {
        strokeWidth: -1
        fillGradient: LinearGradient {
            x1: finish.width * 0.22; y1: 0
            x2: x1 + finish.height * 0.32; y2: finish.height
            GradientStop { position: 0; color: "#38e9eef5" }
            GradientStop { position: 0.55; color: "#16e1e5ec" }
            GradientStop { position: 1; color: "#25101621" }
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
            GradientStop { position: 0; color: "#85f4f6fb" }
            GradientStop { position: 0.38; color: "#30e2e6ef" }
            GradientStop { position: 0.72; color: "#14212934" }
            GradientStop { position: 1; color: "#640d1017" }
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
