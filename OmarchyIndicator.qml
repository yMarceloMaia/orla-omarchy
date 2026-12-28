import QtQuick
import qs.Commons as Commons

Rectangle {
    required property string position
    required property bool focused
    readonly property bool vertical: position === "left" || position === "right"
    property bool slim: false
    // The app only has minimized windows.
    property bool resting: false
    property string indicatorStyle: "line"
    readonly property bool dot: slim && indicatorStyle === "dot"
    readonly property bool pill: slim && indicatorStyle === "pill"
    readonly property int thickness: dot || pill ? 3 : 2
    readonly property int span: dot ? thickness : pill ? Math.round(parent.width * (focused ? 0.9 : 0.5))
        : focused ? Math.round(parent.width * 0.66) : slim ? 8 : 5

    width: vertical ? thickness : span
    height: vertical ? span : thickness
    radius: dot || pill ? thickness / 2 : 0
    // Slim reserves three pixels on each side. Face the workspace on every edge.
    x: !vertical ? Math.round((parent.width - width) / 2)
        : slim ? (position === "left" ? parent.width + 3 - thickness : -3)
        : (position === "left" ? -3 : parent.width + 1)
    y: vertical ? Math.round((parent.height - height) / 2) : slim === (position === "top") ? parent.height + (slim ? 3 - thickness : 1) : -3
    color: focused ? Commons.Color.bar.active : Qt.alpha(Commons.Color.bar.text, resting ? 0.35 : slim ? 0.9 : 0.65)
}
