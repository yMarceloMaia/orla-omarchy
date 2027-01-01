import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import qs.Commons as Commons
import qs.Ui as Ui
import "../../components"
import "BrazilHolidays.js" as BrazilHolidays

ToolButton {
    id: tile
    required property var host
    locale: Tr.locale
    readonly property int dockExtraWidth: 48
    // The hour stays readable with small icons, so the tile is wider than they are.
    readonly property int tightExtra: ownsSlim || host.vertical ? 0 : Math.max(0, (small ? Math.ceil(timeLabel.implicitWidth + dateLabel.implicitWidth) + 18 : 36) - host.preferredEdge)
    readonly property bool small: host.small === true
    readonly property bool compact: host.vertical || host.compact
    readonly property bool keepOpen: panel.visible
    readonly property string timeText: Qt.formatTime(clock.date, "HH:mm")
    readonly property string dateText: clock.date.toLocaleDateString(locale, Locale.LongFormat)
    readonly property color muted: Qt.alpha(host.ink, 0.66)
    property date viewedMonth: new Date()
    readonly property var holidays: BrazilHolidays.forMonth(viewedMonth.getFullYear(), viewedMonth.getMonth())
    readonly property color holidayColor: host.background.hslLightness > 0.5 ? "#984225" : "#ffc19c"

    // On the Slim dock it is the bar's clock: same text, same format, same place in line.
    readonly property bool ownsSlim: host.slim === true
    readonly property var covers: ["omarchy.clock"]
    readonly property var barClock: {
        for (const section of Object.values(host.omarchyShell?.barConfig?.layout ?? {}))
            for (const entry of section)
                if (entry?.id === "omarchy.clock") return entry;
        return {};
    }
    readonly property string barFormat: host.vertical ? barClock.verticalFormat ?? "HH\n—\nmm" : barClock.format ?? "dddd HH:mm"
    implicitWidth: ownsSlim && !host.vertical ? slimClock.implicitWidth : host.edge + tightExtra + (compact ? 0 : dockExtraWidth)
    implicitHeight: ownsSlim && host.vertical ? slimClock.implicitHeight : host.edge
    padding: ownsSlim ? 0 : compact ? 1 : 3
    Accessible.name: timeText + ", " + dateText + ". " + Tr.t("Open calendar")
    onClicked: panel.visible = !panel.visible
    onHoveredChanged: host.tip(tile, hovered)
    HoverHandler { enabled: tile.enabled; cursorShape: Qt.PointingHandCursor }

    // The panel shows one month or the whole year, and opens the way it was left.
    readonly property bool yearView: host.preference("yearView", false) === true
    readonly property int viewedYear: viewedMonth.getFullYear()

    // One month, or one year in the year view.
    function step(direction) {
        viewedMonth = new Date(viewedYear, viewedMonth.getMonth() + direction * (yearView ? 12 : 1), 1, 12);
    }
    function openMonth(month) {
        viewedMonth = new Date(viewedYear, month, 1, 12);
        host.savePreference("yearView", false);
    }

    // A month of the year view: its name opens it, and a holiday says its name under the pointer.
    component MiniMonth: ColumnLayout {
        id: mini
        required property int month
        readonly property bool current: month === clock.date.getMonth() && tile.viewedYear === clock.date.getFullYear()
        readonly property var holidays: BrazilHolidays.forMonth(tile.viewedYear, month)
        spacing: 2
        ToolButton {
            id: monthName
            Layout.fillWidth: true
            implicitHeight: 24
            padding: 0
            text: tile.locale.standaloneMonthName(mini.month, Locale.LongFormat)
            Accessible.name: Tr.t("Open %1").arg(text)
            onClicked: tile.openMonth(mini.month)
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            contentItem: Text {
                leftPadding: 6
                text: monthName.text.charAt(0).toUpperCase() + monthName.text.slice(1)
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                color: mini.current ? tile.host.accent : tile.host.ink
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            background: Rectangle {
                radius: 6
                color: Qt.alpha(tile.host.ink, monthName.hovered ? 0.08 : 0)
                border.width: monthName.visualFocus ? 1.5 : 0
                border.color: tile.host.accent
            }
        }
        DayOfWeekRow {
            id: initials
            Layout.fillWidth: true
            Layout.preferredHeight: 14
            locale: tile.locale
            spacing: 0
            padding: 0
            delegate: Text {
                required property string narrowName
                width: initials.availableWidth / 7
                text: narrowName
                horizontalAlignment: Text.AlignHCenter
                color: Qt.alpha(tile.host.ink, 0.5)
                font.pixelSize: 9
            }
        }
        MonthGrid {
            id: days
            readonly property int dayHeight: 19
            Layout.fillWidth: true
            Layout.preferredHeight: 6 * dayHeight
            locale: tile.locale
            month: mini.month
            year: tile.viewedYear
            spacing: 0
            padding: 0
            delegate: Item {
                id: day
                required property var model
                readonly property bool inMonth: model.month === days.month
                readonly property bool today: inMonth && mini.current && model.day === clock.date.getDate()
                readonly property var holiday: inMonth ? mini.holidays.find(entry => entry.day === model.day) ?? null : null
                width: days.availableWidth / 7
                height: days.dayHeight
                // Neighbouring months have their own grid here, so their days are left out. Transparent rather than
                // hidden: the grid closes the gap of a hidden day, which would put every date on the wrong weekday.
                opacity: inMonth ? 1 : 0
                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(19, parent.width)
                    height: 19
                    radius: height / 2
                    color: Qt.alpha(tile.host.accent, 0.22)
                    border.color: Qt.alpha(tile.host.accent, 0.65)
                    visible: day.today
                }
                Text {
                    anchors.centerIn: parent
                    text: day.model.day
                    color: day.holiday ? tile.holidayColor : tile.host.ink
                    font.pixelSize: 11
                    font.weight: day.today || day.holiday ? Font.Bold : Font.Normal
                }
                HoverHandler { id: dayHover; enabled: !!day.holiday }
                ToolTip.visible: dayHover.hovered
                ToolTip.delay: 250
                ToolTip.text: day.holiday?.name ?? ""
            }
        }
    }

    SystemClock {
        id: clock
        precision: tile.ownsSlim && /s/.test(tile.barFormat.replace(/'[^']*'/g, "")) ? SystemClock.Seconds : SystemClock.Minutes
    }

    Ui.WidgetButton {
        id: slimClock
        visible: tile.ownsSlim
        anchors.centerIn: parent
        width: tile.host.vertical ? barSize : implicitWidth
        height: tile.host.vertical ? implicitHeight : barSize
        bar: Ui.PluginBarApi {
            pluginId: "orla.clock"
            moduleName: "omarchy.clock"
            vertical: tile.host.vertical
            barSize: vertical ? Commons.Style.bar.sizeVertical : Commons.Style.bar.sizeHorizontal
            barForeground: Commons.Color.bar.text
            fontFamily: Commons.Style.font.family
        }
        horizontalMargin: 8.75
        pressFeedbackButtons: Qt.NoButton
        text: clock.date.toLocaleString(Tr.portuguese ? Tr.locale : Qt.locale(Commons.I18n.formatLocale), tile.barFormat.replace(/ww/g, BrazilHolidays.isoWeek(clock.date)))
        onPressed: panel.visible = !panel.visible
    }

    contentItem: Item {
        visible: !tile.ownsSlim
        Grid {
            anchors.centerIn: parent
            // One line beside small icons, and the hour over the minutes on a narrow dock.
            columns: tile.small && !tile.host.vertical ? 2 : 1
            columnSpacing: 6
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
            Text {
                id: timeLabel
                text: tile.small && tile.host.vertical ? tile.timeText.replace(":", "\n") : tile.timeText
                lineHeight: tile.small && tile.host.vertical ? 0.85 : 1
                horizontalAlignment: Text.AlignHCenter
                color: tile.host.ink
                font.pixelSize: !tile.compact ? 15 : tile.small ? (tile.host.vertical ? 10 : 12)
                    : Math.max(tile.host.vertical ? 9 : 11, Math.min(15, Math.round(tile.host.edge * (tile.host.flatTiles ? 0.34 : 0.29))))
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
            Text {
                id: dateLabel
                visible: !tile.small || !tile.host.vertical
                text: clock.date.toLocaleDateString(tile.locale, tile.compact ? "dd/MM" : "ddd, d MMM")
                color: tile.muted
                font.pixelSize: !tile.compact ? 12 : tile.small ? 11
                    : Math.max(tile.host.vertical ? 8 : 9, Math.min(12, Math.round(tile.host.edge * (tile.host.flatTiles ? 0.29 : 0.25))))
            }
        }
    }

    background: TileFace {
        visible: !tile.ownsSlim
        ink: tile.host.ink
        surface: tile.host.background
        tone: tile.host.accent
        hovered: tile.hovered
        active: tile.keepOpen
        focused: tile.visualFocus
        raised: tile.host.cfg.tileFill === "raised"
        vertical: tile.host.vertical
        leftEdge: tile.host.leftEdge
        topEdge: tile.host.topEdge === true
    }

    DockPanel {
        id: panel
        tile: tile
        host: tile.host
        preferredWidth: tile.yearView ? 760 : 330
        maxHeight: tile.yearView ? 760 : 620
        title: tile.timeText
        subtitle: tile.dateText
        onVisibleChanged: if (visible) tile.viewedMonth = clock.date

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: tile.yearView ? tile.viewedYear : Tr.date(tile.viewedMonth, "MMMM yyyy")
                elide: Text.ElideRight
                color: tile.host.ink
                font.pixelSize: 14
                font.weight: Font.DemiBold
            }
            IconButton {
                ink: tile.host.ink
                tone: tile.host.accent
                primary: tile.yearView
                glyph: "grid"
                label: tile.yearView ? Tr.t("Month") : Tr.t("Year")
                onClicked: tile.host.savePreference("yearView", !tile.yearView)
            }
            IconButton {
                ink: tile.host.ink
                tone: tile.host.accent
                glyph: "calendar"
                tip: Tr.t("Today")
                onClicked: tile.viewedMonth = clock.date
            }
            IconButton {
                ink: tile.host.ink
                glyph: "back"
                tip: tile.yearView ? Tr.t("Previous year") : Tr.t("Previous month")
                onClicked: tile.step(-1)
            }
            IconButton {
                ink: tile.host.ink
                glyph: "chevron"
                tip: tile.yearView ? Tr.t("Next year") : Tr.t("Next month")
                onClicked: tile.step(1)
            }
        }

        Shortcut { sequence: "Left"; enabled: panel.visible; onActivated: tile.step(-1) }
        Shortcut { sequence: "Right"; enabled: panel.visible; onActivated: tile.step(1) }

        Loader {
            Layout.fillWidth: true
            Layout.fillHeight: true
            // Twelve grids: built only while they are looked at.
            active: panel.visible && tile.yearView
            visible: active
            sourceComponent: ScrollView {
                id: yearScroll
                contentWidth: availableWidth
                implicitHeight: yearContent.implicitHeight
                clip: true
                ColumnLayout {
                    id: yearContent
                    width: yearScroll.availableWidth
                    spacing: 14
                    GridLayout {
                        id: months
                        Layout.fillWidth: true
                        columns: width >= 640 ? 4 : width >= 480 ? 3 : 2
                        uniformCellWidths: true
                        columnSpacing: 20
                        rowSpacing: 12
                        Repeater {
                            model: 12
                            MiniMonth {
                                required property int index
                                month: index
                                Layout.fillWidth: true
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5
                        Text {
                            text: "Feriados nacionais · Brasil"
                            color: tile.muted
                            font.pixelSize: 11
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: months.columns === 4 ? 3 : 2
                            uniformCellWidths: true
                            columnSpacing: 20
                            rowSpacing: 4
                            Repeater {
                                model: BrazilHolidays.forYear(tile.viewedYear)
                                delegate: RowLayout {
                                    id: yearHoliday
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        Layout.preferredWidth: 44
                                        text: new Date(tile.viewedYear, yearHoliday.modelData.month, yearHoliday.modelData.day, 12).toLocaleDateString(tile.locale, "d MMM")
                                        color: tile.holidayColor
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: yearHoliday.modelData.name
                                        elide: Text.ElideRight
                                        color: tile.host.ink
                                        font.pixelSize: 11
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        ColumnLayout {
            visible: !tile.yearView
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
            visible: !tile.yearView && tile.holidays.length > 0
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
