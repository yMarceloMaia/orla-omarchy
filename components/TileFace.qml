import QtQuick

// The face of a dock tile. While the tile's panel is open, the face takes the widget's tone
// and an ActiveMark points at the panel, so it is clear which tile owns which panel.
Rectangle {
    id: face
    required property color ink
    required property color surface
    property color tone: ink
    property bool hovered: false
    property bool active: false
    property bool focused: false
    property bool raised: false
    property bool vertical: false
    property bool leftEdge: false
    property bool topEdge: false
    // Small tiles keep their corners clear of what is in them.
    radius: Math.min(10, Math.min(width, height) * 0.28)
    color: active ? Qt.tint(surface, Qt.alpha(tone, hovered ? 0.22 : 0.17))
                  : Qt.tint(surface, Qt.alpha(ink, hovered ? 0.10 : 0.04))
    border.width: active || focused ? 1.5 : 1
    border.color: active ? Qt.alpha(tone, 0.9) : focused ? tone : Qt.alpha(ink, 0.18)
    Behavior on color {
        ColorAnimation { duration: 140 }
    }
    WidgetBevel { ink: face.ink; visible: face.raised }
    ActiveMark {
        active: face.active
        tone: face.tone
        vertical: face.vertical
        leftEdge: face.leftEdge
        topEdge: face.topEdge
    }
}
