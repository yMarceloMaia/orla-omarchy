import QtQuick
import qs.Commons as Commons

Text {
    anchors.centerIn: parent
    font.family: "omarchy"
    font.pixelSize: Math.round(Math.min(parent.width, parent.height) * 0.62)
    text: "\ue900"
    color: Commons.Color.bar.text
}
