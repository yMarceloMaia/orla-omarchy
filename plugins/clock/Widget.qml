import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import "../../components"
import "BrazilHolidays.js" as BrazilHolidays

ToolButton {
    id: tile
    required property var host
    readonly property int dockExtraWidth: 48
    readonly property bool compact: host.vertical || host.compact
    readonly property bool keepOpen: panel.visible
    readonly property string timeText: Qt.formatTime(clock.date, "HH:mm")
    readonly property string dateText: clock.date.toLocaleDateString(locale, Locale.LongFormat)
    readonly property color muted: Qt.alpha(host.ink, 0.66)
    property date viewedMonth: new Date()
    readonly property var holidays: BrazilHolidays.forMonth(viewedMonth.getFullYear(), viewedMonth.getMonth())
    readonly property color holidayColor: host.background.hslLightness > 0.5 ? "#984225" : "#ffc19c"

    implicitWidth: host.edge + (compact ? 0 : dockExtraWidth)
    implicitHeight: host.edge
    padding: 3
    Accessible.name: timeText + ", " + dateText + ". Open calendar"
    onClicked: panel.visible = !panel.visible
    onHoveredChanged: host.tip(tile, hovered)
    HoverHandler { enabled: tile.enabled; cursorShape: Qt.PointingHandCursor }

    function showMonth(offset) {
        viewedMonth = new Date(viewedMonth.getFullYear(), viewedMonth.getMonth() + offset, 1, 12);
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    contentItem: Column {
        spacing: 0
        topPadding: Math.max(0, (height - timeLabel.height - dateLabel.height) / 2)
        Text {
            id: timeLabel
            width: parent.width
            text: tile.timeText
            horizontalAlignment: Text.AlignHCenter
            color: tile.host.ink
            font.pixelSize: tile.compact ? 9 : 15
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
        Text {
            id: dateLabel
            width: parent.width
            text: clock.date.toLocaleDateString(tile.locale, tile.compact ? "dd/MM" : "ddd, d MMM")
            horizontalAlignment: Text.AlignHCenter
            color: tile.muted
            elide: Text.ElideRight
            font.pixelSize: tile.compact ? 8 : 10
        }
    }

    background: TileFace {
        ink: tile.host.ink
        surface: tile.host.background
        tone: tile.host.accent
        hovered: tile.hovered
        active: tile.keepOpen
        focused: tile.visualFocus
        raised: tile.host.cfg.tileFill === "raised"
        vertical: tile.host.vertical
        leftEdge: tile.host.leftEdge
    }

    DockPanel {
        id: panel
        tile: tile
        host: tile.host
        preferredWidth: 330
        title: tile.timeText
        subtitle: tile.dateText
        onVisibleChanged: if (visible) tile.viewedMonth = clock.date

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: tile.viewedMonth.toLocaleDateString(tile.locale, "MMMM yyyy")
                elide: Text.ElideRight
                color: tile.host.ink
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }
            IconButton {
                ink: tile.host.ink
                tone: tile.host.accent
                glyph: "calendar"
                tip: "Today"
                onClicked: tile.viewedMonth = clock.date
            }
            IconButton {
                ink: tile.host.ink
                glyph: "back"
                tip: "Previous month"
                onClicked: tile.showMonth(-1)
            }
            IconButton {
                ink: tile.host.ink
                glyph: "chevron"
                tip: "Next month"
                onClicked: tile.showMonth(1)
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            DayOfWeekRow {
                id: weekdays
                Layout.fillWidth: true
                Layout.preferredHeight: 18
                locale: tile.locale
                spacing: 0
                padding: 0
                delegate: Text {
                    required property string shortName
                    width: weekdays.availableWidth / 7
                    text: shortName
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    color: tile.muted
                    font.pixelSize: 11
                }
            }
            MonthGrid {
                id: monthGrid
                readonly property int dayHeight: 30
                Layout.fillWidth: true
                Layout.preferredHeight: 6 * dayHeight
                locale: tile.locale
                month: tile.viewedMonth.getMonth()
                year: tile.viewedMonth.getFullYear()
                spacing: 0
                padding: 0
                delegate: Item {
                    id: dayCell
                    required property var model
                    readonly property bool currentMonth: model.month === monthGrid.month
                    readonly property bool today: currentMonth && model.day === clock.date.getDate()
                        && model.month === clock.date.getMonth() && model.year === clock.date.getFullYear()
                    readonly property bool holiday: currentMonth && tile.holidays.some(entry => entry.day === model.day)
                    width: monthGrid.availableWidth / 7
                    height: monthGrid.dayHeight
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(26, parent.width)
                        height: 26
                        radius: height / 2
                        color: Qt.alpha(tile.host.accent, 0.22)
                        border.color: Qt.alpha(tile.host.accent, 0.65)
                        visible: dayCell.today
                    }
                    Text {
                        anchors.centerIn: parent
                        text: dayCell.model.day
                        color: dayCell.currentMonth ? tile.host.ink : Qt.alpha(tile.host.ink, 0.36)
                        font.pixelSize: 12
                        font.weight: dayCell.today ? Font.DemiBold : Font.Normal
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        width: 4
                        height: 4
                        radius: 2
                        color: tile.holidayColor
                        visible: dayCell.holiday
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: tile.holidays.length > 0
            spacing: 5
            Text {
                text: "Feriados nacionais · Brasil"
                color: tile.muted
                font.pixelSize: 11
            }
            Repeater {
                model: tile.holidays
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: modelData.day.toString().padStart(2, "0")
                        color: tile.holidayColor
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        text: modelData.name
                        wrapMode: Text.WordWrap
                        color: tile.host.ink
                        font.pixelSize: 12
                    }
                }
            }
        }
    }
}
