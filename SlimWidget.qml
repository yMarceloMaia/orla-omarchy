import QtQuick
import qs.Commons as Commons
import Quickshell.Services.Mpris
import "SlimStatus.js" as SlimStatus

// The original widget keeps its pointer handlers, shortcuts and popup anchor.
Item {
    id: face
    required property var host
    readonly property var status: SlimStatus.status(host.pluginId, host.item)
    readonly property bool running: host.pluginId === "orla.media"
        ? Mpris.players.values.some(player => player.isPlaying) : !!status.running
    readonly property bool keyboardFocus: host.item?.visualFocus === true
    readonly property color highlight: Commons.Color.accent
    readonly property color notice: status.badgeColor || (status.alert ? Commons.Color.bar.active : Commons.Color.bar.text)
    // A widget can show a short text of its own in place of an icon.
    readonly property string glyph: host.item?.slimText || (({
        "orla.clickup": "\uf0ae", "orla.clock": "\uf017", "orla.docker": "\uf308",
        "orla.github": "\uf09b", "orla.http": "\uf0ec", "orla.media": "\uf001", "orla.notes": "\uf249",
        "orla.project-commands": "\uf120", "orla.project-monitor": "\uf108",
        "orla.reminders": "\uf0f3", "orla.status": "\uf1de", "orla.system-monitor": "\uf201",
        "orla.tray": "\uf01c", "orla.usage": "\uf0e4", "orla.vpn": "\uf023"
    })[host.pluginId] ?? "")
    visible: !!glyph && !!host.item
    HoverHandler { id: hover; blocking: false }
    Rectangle {
        anchors.fill: parent
        radius: 3
        color: Qt.alpha(Commons.Color.bar.text, hover.hovered ? 0.10 : 0)
        border.width: face.keyboardFocus ? 1 : 0
        border.color: face.highlight
    }
    Text {
        anchors.centerIn: parent
        text: face.glyph
        font.family: Commons.Style.fontFamily
        font.pixelSize: Math.min(parent.width - 2, Commons.Style.bar.iconFont)
        color: face.host.keepOpen ? face.highlight : Commons.Color.bar.text
    }
    Rectangle {
        visible: face.running || !!face.status.pending
        width: face.host.vertical ? 2 : 8
        height: face.host.vertical ? 8 : 2
        x: face.host.vertical ? (face.host.leftEdge ? -3 : parent.width + 1) : (parent.width - width) / 2
        y: face.host.vertical ? (parent.height - height) / 2 : face.host.topEdge ? -3 : parent.height + 1
        color: face.status.pending ? Commons.Color.warning : face.highlight
    }
    Rectangle {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: -1
        anchors.topMargin: -2
        visible: face.status.count > 0 || !!face.status.alert
        height: face.status.count > 0 ? 11 : 7
        width: Math.max(height, number.implicitWidth + 4)
        radius: height / 2
        color: Commons.Color.bar.background
        border.width: face.status.count > 0 ? 0 : 2
        border.color: face.notice
        Text {
            id: number
            anchors.centerIn: parent
            text: face.status.count > 0 ? Math.min(9, face.status.count) + (face.status.count > 9 ? "+" : "") : ""
            font.family: Commons.Style.fontFamily
            font.pixelSize: 9
            font.weight: Font.Bold
            color: face.notice
        }
    }
}
