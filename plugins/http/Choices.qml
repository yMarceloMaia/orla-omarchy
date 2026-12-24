import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../../components"

// A menu: [{ id, label, detail?, color?, glyph?, danger?, checked?, line? }]. `line` draws a divider above the entry.
Popup {
    id: menu
    required property var ui
    property var options: []
    property string current: ""
    signal picked(string id)
    popupType: Popup.Item
    modal: true
    dim: false
    focus: true
    padding: 5
    margins: 8
    width: 230
    height: Math.min(implicitHeight, 380)
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    onAboutToShow: list.currentIndex = Math.max(0, options.findIndex(option => option.id === current))
    onOpened: list.forceActiveFocus()
    function choose(option) {
        close();
        // After the popup gives focus back, so a dialog the choice opens can take it.
        Qt.callLater(picked, option.id);
    }
    background: Rectangle {
        radius: 10
        color: menu.ui.background
        border.color: Qt.alpha(menu.ui.ink, 0.22)
    }
    contentItem: ListView {
        id: list
        implicitHeight: contentHeight
        model: menu.options
        clip: true
        keyNavigationWraps: true
        boundsBehavior: Flickable.StopAtBounds
        highlightMoveDuration: 0
        ScrollBar.vertical: ScrollBar {}
        Keys.onReturnPressed: menu.choose(menu.options[currentIndex])
        Keys.onEnterPressed: menu.choose(menu.options[currentIndex])
        Keys.onSpacePressed: menu.choose(menu.options[currentIndex])
        delegate: Item {
            id: entry
            required property var modelData
            required property int index
            width: ListView.view.width
            implicitHeight: (modelData.line ? 9 : 0) + 30
            Accessible.role: Accessible.MenuItem
            Accessible.name: modelData.label
            Rectangle {
                visible: !!entry.modelData.line
                y: 4
                width: parent.width
                height: 1
                color: menu.ui.line
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 30
                radius: 7
                color: entry.ListView.isCurrentItem ? Qt.alpha(menu.ui.ink, 0.09) : "transparent"
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 9
                    anchors.rightMargin: 9
                    spacing: 8
                    Rectangle {
                        visible: !!entry.modelData.color && !entry.modelData.glyph
                        implicitWidth: 8
                        implicitHeight: 8
                        radius: 4
                        color: entry.modelData.color || "transparent"
                    }
                    LineIcon {
                        visible: !!entry.modelData.glyph
                        width: 14
                        height: 14
                        name: entry.modelData.glyph ?? ""
                        color: entry.modelData.color || (entry.modelData.danger ? menu.ui.bad : menu.ui.muted)
                    }
                    Text {
                        Layout.fillWidth: true
                        text: entry.modelData.label
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: entry.modelData.danger ? menu.ui.bad : menu.ui.ink
                        font.pixelSize: 13
                    }
                    Text {
                        visible: !!text
                        text: entry.modelData.detail ?? ""
                        textFormat: Text.PlainText
                        color: menu.ui.faint
                        font.pixelSize: 11
                    }
                    LineIcon {
                        visible: entry.modelData.checked ?? (!!menu.current && entry.modelData.id === menu.current)
                        width: 13
                        height: 13
                        name: "check"
                        color: menu.ui.tone
                    }
                }
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: if (hovered) list.currentIndex = entry.index
                }
                TapHandler { onTapped: menu.choose(entry.modelData) }
            }
        }
    }
}
