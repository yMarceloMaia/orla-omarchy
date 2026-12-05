import QtQuick

// The background of a widget panel. With the glass finish on, only this fill turns translucent over the
// compositor's blur; everything drawn on top of it (text, controls, lists) stays opaque and sharp.
Rectangle {
    id: surface
    required property color ink
    required property color background
    property bool glass: false
    property real glassOpacity: 0.5
    // Panels hold text, so they stay a little more solid than the dock.
    readonly property real fill: glass ? Math.min(0.94, Math.max(0.55, glassOpacity + 0.22)) : 1
    readonly property bool light: background.hslLightness > 0.5
    color: Qt.alpha(background, fill)
    border.color: glass ? Qt.alpha(light ? ink : "white", light ? 0.22 : 0.2) : Qt.alpha(ink, 0.2)
    Rectangle {
        visible: surface.glass
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 1
        height: Math.min(parent.height * 0.4, 140)
        radius: Math.max(0, parent.radius - 1)
        gradient: Gradient {
            // Scales with the fill, so the transparency setting changes the whole pane evenly.
            GradientStop { position: 0; color: Qt.alpha("white", (surface.light ? 0.22 : 0.08) * surface.fill) }
            GradientStop { position: 1; color: "#00ffffff" }
        }
    }
}
