import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"
import "Status.js" as Status

// The status center: Omarchy's top-bar widgets (network, audio, Bluetooth, tray, …) in a panel that
// opens from the dock. Each widget is the bar's own, given a bar API as if it sat on a bottom bar,
// so its popups and panels open upwards from it.
ToolButton {
    id: tile
    required property var host
    readonly property var omarchyShell: host.omarchyShell
    readonly property var registry: host.barWidgetRegistry
    readonly property bool keepOpen: panel.visible || !!popoutOwner
    readonly property string screenName: panel.dock?.screen?.name ?? ""
    // Orla shows these itself (the clock and calendar, and the workspaces through its per-workspace dock),
    // and a spacer only means something on a bar.
    readonly property var covered: ["omarchy.clock", "omarchy.spacer"]
    readonly property var entries: Status.entries(omarchyShell?.barConfig?.layout || {}, registry?.widgets, covered)
    readonly property var pinned: host.preference("pinned", [])
    readonly property var hiddenIds: host.preference("hidden", [])
    readonly property var groups: Status.sections(entries, pinned)
    // Cards with something to show right now.
    property int showingCount: 0
    property string query: ""
    // Choosing what appears: every widget is listed, with buttons to pin and hide it.
    property bool arranging: false
    readonly property color muted: Qt.alpha(host.ink, 0.66)
    implicitWidth: host.edge
    implicitHeight: host.edge
    padding: 5
    Accessible.name: "Status center"
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    onClicked: panel.visible = !panel.visible

    // The widgets' panels open beside the status center, on its side with more room: to them the
    // center's edge is the bar's edge, at this distance from the screen's.
    readonly property rect card: panel.cardRect
    readonly property bool panelsOnRight: host.screenWidth - (card.x + card.width) >= card.x
    readonly property string barSide: panelsOnRight ? "left" : "right"
    readonly property int barThickness: Math.round(panelsOnRight ? card.x + card.width : host.screenWidth - card.x)

    // The buttons inside a widget. With only one, the whole card presses it; with several (the tray, the
    // indicators) each keeps its own click.
    function buttons(item, depth, out) {
        if (!item || depth > 12 || item.visible === false)
            return out;
        if (typeof item.triggerPress === "function")
            out.push(item);
        else
            for (const child of item.children || [])
                buttons(child, depth + 1, out);
        return out;
    }

    // The one popout open at a time, as the bar keeps it: opening another closes this one.
    property var popoutApi: null
    property var popoutOwner: null
    function requestPopout(api, owner) {
        if (popoutOwner && popoutOwner !== owner && typeof popoutOwner.close === "function")
            popoutOwner.close();
        popoutApi = api;
        popoutOwner = owner;
    }
    function releasePopout(api, owner) {
        if (popoutOwner === owner) {
            popoutOwner = null;
            popoutApi = null;
        }
    }
    function closePopout() {
        if (popoutOwner && typeof popoutOwner.close === "function")
            popoutOwner.close();
        popoutOwner = null;
        popoutApi = null;
    }

    // Opened from the shortcut on the focused monitor.
    Connections {
        target: tile.host.service
        function onOpenOnChanged() {
            if (!tile.screenName && !tile.host.service.openOn)
                return;
            panel.visible = tile.host.service.openOn === tile.screenName;
            // Nobody has the pointer on the dock here, so the keyboard can come along at once.
            if (panel.visible)
                panel.acceptsKeyboard = true;
        }
    }

    contentItem: Item {
        LineIcon {
            anchors.centerIn: parent
            width: Math.round(tile.host.edge * 0.42)
            height: width
            name: "sliders"
            color: panel.visible ? tile.host.accent : tile.host.ink
        }
    }
    background: TileFace {
        ink: tile.host.ink
        surface: tile.host.background
        tone: tile.host.accent
        hovered: tile.hovered
        active: panel.visible
        focused: tile.visualFocus
        raised: tile.host.cfg.tileFill === "raised"
        vertical: tile.host.vertical
        leftEdge: tile.host.leftEdge
        topEdge: tile.host.topEdge === true
    }

    Component {
        id: barApiComponent
        PluginBarApi {
            // Widgets lay themselves out by barSize, so that is the bar's real one. Omarchy's panels ask here first how
            // far from the screen's edge to open: beside this panel, as if it were the bar.
            function barSizeFor(screenName) { return tile.barThickness; }
        }
    }

    // The shell a bar widget calls into. Orla's own plugin API may not open another plugin's panel
    // (the menu, the audio panel from the microphone, Wi-Fi QR, speed test), so those go through
    // the shell's IPC, which any session command can use; everything else is Orla's API as it is.
    QtObject {
        id: widgetShell
        readonly property var base: tile.omarchyShell
        readonly property var barConfig: base?.barConfig ?? ({})
        readonly property var bar: base?.bar ?? null
        readonly property bool sessionLocked: base?.sessionLocked ?? false
        function serviceFor(id) { return base?.serviceFor(id) ?? null; }
        function firstPartyServiceFor(id) { return base?.firstPartyServiceFor(id) ?? tile.host.service?.serviceFor(id) ?? null; }
        function pluginShellForBarEntry(ownerId, moduleName) { return base?.pluginShellForBarEntry(ownerId, moduleName) ?? null; }
        function updateEntryInline(id, settings) { return base?.updateEntryInline(id, settings) ?? false; }
        function mutateShellConfig(mutator) { return base?.mutateShellConfig(mutator) ?? false; }
        function isPluginOpen(id) { return base?.isPluginOpen(id) ?? false; }
        function summon(id, payload) {
            tile.closePopout();
            Quickshell.execDetached(["omarchy-shell", "-q", "shell", "summon", String(id), String(payload || "{}")]);
            return true;
        }
        function toggle(id, payload) {
            tile.closePopout();
            Quickshell.execDetached(["omarchy-shell", "-q", "shell", "toggle", String(id), String(payload || "{}")]);
            return true;
        }
        function hide(id) {
            Quickshell.execDetached(["omarchy-shell", "-q", "shell", "hide", String(id)]);
            return true;
        }
    }

    // A bar widget in a card of its own, given a bar API the way Omarchy's bar gives it one.
    component WidgetCard: Rectangle {
        id: chip
        required property var entry
        property real columnWidth: 180
        property int columns: 3
        property int gap: 8
        readonly property var registryEntry: tile.registry?.widgets?.[entry.widget] ?? null
        readonly property bool pinned: tile.pinned.includes(entry.id)
        readonly property bool hiddenByUser: tile.hiddenIds.includes(entry.id)
        // A widget with nothing to show (an indicator that is off, a device that is not plugged in) stays out.
        readonly property bool showing: !!widget && widget.visible !== false && (widget.implicitWidth ?? 0) > 3
        readonly property bool listed: (tile.arranging || showing && !hiddenByUser) && Status.matches(entry, live, tile.query)
        readonly property var targets: showing ? tile.buttons(widget, 0, []) : []
        readonly property var target: targets.length === 1 ? targets[0] : null
        readonly property bool alert: targets.some(each => each.active === true && each.useActiveColor !== false)
        readonly property bool open: !!tile.popoutOwner && tile.popoutApi === api
        readonly property bool on: !!entry.toggle && target?.effectiveActive === true
        readonly property string live: entry.toggle ? (target ? Status.state(entry, on, target.tooltipText) : "") : Status.live(targets.map(each => each.tooltipText), entry.name)
        // The tooltip of the icon under the pointer, for widgets with several.
        property string hint: ""
        property var api: null
        function press(button) {
            if (tile.arranging || !target)
                return;
            target.triggerPress(button);
            if (entry.toggle)
                settle.restart();
        }
        // Omarchy tells the bar's own copy when a toggle changes, not this one: ask again after a press. The recorder
        // and the reminders also change elsewhere; the rest is not polled, since some of those checks are logged.
        Timer {
            id: settle
            interval: 1200
            onTriggered: widget?.refresh?.()
        }
        Timer {
            running: panel.visible && chip.showing && ["ScreenRecording", "Reminder"].includes(chip.entry.toggle)
            interval: 3000
            repeat: true
            onTriggered: widget.refresh()
        }
        // Collapsed rather than hidden: an item inside a hidden parent reports itself hidden too,
        // and the widget's own visibility is what decides whether it shows.
        clip: true
        opacity: !listed ? 0 : tile.arranging && (hiddenByUser || !showing) ? 0.55 : 1
        readonly property int span: Status.span(showing ? widget.implicitWidth : 0, columnWidth, gap, columns)
        width: listed ? Math.floor(columnWidth * span + gap * (span - 1)) : 0
        height: listed ? 56 : 0
        radius: 11
        color: open || on ? Qt.alpha(tile.host.accent, pressArea.containsPress ? 0.26 : 0.17) : Qt.alpha(tile.host.ink, pressArea.pressed ? 0.14 : cardHover.hovered && !tile.arranging ? 0.095 : 0.05)
        border.width: activeFocus ? 1.5 : open ? 1 : 0
        border.color: Qt.alpha(tile.host.accent, activeFocus ? 1 : 0.6)
        activeFocusOnTab: listed
        Accessible.role: Accessible.Button
        Accessible.name: entry.name
        Accessible.checkable: !!entry.toggle
        Accessible.checked: on
        Accessible.description: detail.text
        Accessible.onPressAction: press(Qt.LeftButton)
        Keys.onPressed: event => {
            const arrows = {[Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1]}[event.key];
            event.accepted = true;
            if (arrows)
                panel.moveFocus(chip, arrows[0], arrows[1]);
            else if ([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key))
                press(event.modifiers & Qt.ShiftModifier ? Qt.RightButton : Qt.LeftButton);
            else if (event.key === Qt.Key_Menu)
                press(Qt.RightButton);
            else
                event.accepted = false;
        }
        onActiveFocusChanged: if (activeFocus) panel.reveal(chip)
        HoverHandler { id: cardHover; cursorShape: chip.target && !tile.arranging ? Qt.PointingHandCursor : Qt.ArrowCursor }
        Component.onCompleted: {
            api = barApiComponent.createObject(chip, {
                pluginId: entry.widget,
                moduleName: entry.widget,
                shell: widgetShell,
                foreground: tile.host.ink,
                barForeground: tile.host.ink,
                background: tile.host.background,
                urgent: Commons.Color.bar.active,
                fontFamily: Style.font.family,
                vertical: false,
                _run: command => Util.execDetached(command),
                _showTooltip: (target, text) => chip.hint = text,
                _hideTooltip: () => chip.hint = "",
                _requestPopout: owner => tile.requestPopout(chip.api, owner),
                _releasePopout: owner => tile.releasePopout(chip.api, owner),
                _moduleWidgets: id => panel.widgetsOf(id)
            });
            api.position = Qt.binding(() => tile.barSide);
            api.barSize = Qt.binding(() => Style.bar.sizeHorizontal);
            // Holds the tray's drawer open: a card has room for every icon.
            api.traySectionPopoutOpen = entry.widget === "omarchy.tray";
            api.activePopout = Qt.binding(() => tile.popoutApi === chip.api ? tile.popoutOwner
                : (tile.popoutOwner ? chip.api.foreignPopoutMarker : null));
            // A hidden widget is not even built, so its watchers do not run either.
            ready = true;
        }
        property bool ready: false
        readonly property var wanted: ready && (!hiddenByUser || tile.arranging) ? registryEntry?.component ?? null : null
        // Created by hand rather than by a Loader, which cannot pass a component its first values: a toggle has to
        // start out limited to its own item, or it would probe all of them.
        property Item widget: null
        onWantedChanged: {
            widget?.destroy();
            widget = wanted?.createObject(holder, entry.toggle ? {settings: entry.settings} : {}) ?? null;
            if (!widget)
                return;
            if ("fixedEdge" in widget) widget.fixedEdge = "center";
            if ("moduleName" in widget) widget.moduleName = entry.widget;
            if (!entry.toggle && "settings" in widget) widget.settings = entry.settings;
            if ("bar" in widget) widget.bar = api;
        }
        // The whole card takes the click, not only the icon: it goes to the widget's own button.
        MouseArea {
            id: pressArea
            anchors.fill: parent
            enabled: !tile.arranging
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: mouse => chip.press(mouse.button)
            onWheel: wheel => {
                // Volume and the like follow the wheel over their icon; elsewhere on the card it scrolls the list.
                wheel.accepted = !!chip.target && wheel.x < holder.x + holder.width + 6;
                if (wheel.accepted)
                    chip.target.wheelMoved(wheel.angleDelta.y);
            }
        }
        Item {
            id: holder
            enabled: !tile.arranging
            x: 10 + Math.max(0, (30 - width) / 2)
            anchors.verticalCenter: parent.verticalCenter
            width: chip.widget?.implicitWidth ?? 0
            height: Style.bar.sizeHorizontal
            Binding { target: chip.widget; property: "width"; value: holder.width }
            Binding { target: chip.widget; property: "height"; value: holder.height }
        }
        LineIcon {
            visible: !chip.showing
            x: 17
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 16
            name: "sliders"
            color: tile.muted
        }
        Column {
            anchors.left: parent.left
            anchors.leftMargin: chip.showing ? Math.max(48, holder.x + holder.width + 8) : 48
            anchors.right: actions.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                text: chip.entry.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: tile.host.ink
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            Text {
                id: detail
                width: parent.width
                text: tile.arranging && chip.hiddenByUser ? "Hidden" : tile.arranging && !chip.showing ? "Nothing to show right now" : chip.hint || chip.live || chip.entry.description
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: chip.alert ? Commons.Color.bar.active : Qt.alpha(tile.host.ink, chip.hint || chip.live ? 0.74 : 0.52)
                font.pixelSize: 11
            }
        }
        Row {
            id: actions
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            IconButton {
                visible: tile.arranging || chip.pinned || cardHover.hovered
                implicitWidth: 24
                implicitHeight: 24
                ink: tile.host.ink
                tone: tile.host.accent
                primary: tile.arranging && chip.pinned
                glyph: chip.pinned ? "pinned" : "pin"
                tip: chip.pinned ? "Unpin" : "Pin to the top"
                focusPolicy: Qt.NoFocus
                onClicked: tile.host.savePreference("pinned", Status.toggled(tile.pinned, chip.entry.id))
            }
            IconButton {
                visible: tile.arranging
                implicitWidth: 24
                implicitHeight: 24
                ink: tile.host.ink
                glyph: chip.hiddenByUser ? "eye-off" : "eye"
                tip: chip.hiddenByUser ? "Show in the status center" : "Hide from the status center"
                focusPolicy: Qt.NoFocus
                onClicked: tile.host.savePreference("hidden", Status.toggled(tile.hiddenIds, chip.entry.id))
            }
        }
        ToolTip.visible: cardHover.hovered && detail.truncated && !tile.arranging
        ToolTip.delay: 700
        ToolTip.text: detail.text
    }

    DockPanel {
        id: panel
        tile: tile
        host: tile.host
        fullSurface: true
        preferredWidth: 620
        maxHeight: 680
        title: "Status center"
        subtitle: !tile.omarchyShell ? "Needs Orla running as an Omarchy shell plugin"
            : tile.arranging ? "Pin what you use most and hide the rest"
            : tile.showingCount + (tile.showingCount === 1 ? " widget" : " widgets") + " from Omarchy's bar"
        leading: Rectangle {
            width: 36
            height: 36
            radius: 10
            color: Qt.alpha(tile.host.accent, 0.13)
            LineIcon {
                anchors.centerIn: parent
                width: 18
                height: 18
                name: "sliders"
                color: tile.host.accent
            }
        }
        trailing: IconButton {
            visible: tile.entries.length > 0
            ink: tile.host.ink
            tone: tile.host.accent
            primary: tile.arranging
            glyph: tile.arranging ? "check" : "edit"
            label: tile.arranging ? "Done" : ""
            tip: "Pin and hide widgets"
            onClicked: {
                tile.closePopout();
                tile.arranging = !tile.arranging;
            }
        }
        onVisibleChanged: if (tile.host.service) tile.host.service.watchers += visible ? 1 : -1
        Component.onDestruction: if (visible && tile.host.service) tile.host.service.watchers--
        onDismissed: {
            tile.closePopout();
            tile.arranging = false;
            search.text = "";
            if (tile.host.service && tile.host.service.openOn === tile.screenName)
                tile.host.service.openOn = "";
        }
        onAcceptsKeyboardChanged: if (acceptsKeyboard) search.forceActiveFocus()

        // Every copy of a bar widget in this panel, as the bar answers for its own.
        function widgetsOf(id) {
            const out = [];
            for (let at = 0; at < groupList.count; at++) {
                const cells = groupList.itemAt(at)?.cells;
                for (let index = 0; index < (cells?.count ?? 0); index++) {
                    const card = cells.itemAt(index);
                    if (card?.widget && card.entry.widget === id)
                        out.push(card.widget);
                }
            }
            return out;
        }
        function cards() {
            const out = [];
            for (let at = 0; at < groupList.count; at++) {
                const cells = groupList.itemAt(at)?.cells;
                for (let index = 0; index < (cells?.count ?? 0); index++)
                    if (cells.itemAt(index)?.listed)
                        out.push(cells.itemAt(index));
            }
            return out;
        }
        function moveFocus(from, dx, dy) {
            const list = cards();
            const next = Status.step(list.map(card => card.mapToItem(sections, 0, 0, card.width, card.height)), list.indexOf(from), dx, dy);
            if (next >= 0)
                list[next].forceActiveFocus();
            else if (dy < 0 && search.visible)
                search.forceActiveFocus();
        }
        function reveal(card) {
            const view = scroll.contentItem;
            const y = card.mapToItem(sections, 0, 0).y;
            if (y - 26 < view.contentY)
                view.contentY = Math.max(0, y - 26);
            else if (y + card.height + 4 > view.contentY + view.height)
                view.contentY = y + card.height + 4 - view.height;
        }

        TextField {
            id: search
            visible: tile.entries.length > 5
            Layout.fillWidth: true
            implicitHeight: 34
            leftPadding: 32
            rightPadding: 8
            verticalAlignment: TextInput.AlignVCenter
            placeholderText: "Search"
            placeholderTextColor: Qt.alpha(tile.host.ink, 0.5)
            color: tile.host.ink
            selectByMouse: true
            font.family: Qt.application.font.family
            font.pixelSize: 13
            Accessible.name: "Search widgets"
            onTextChanged: {
                // The panel keeps its height while results come and go.
                if (text && !tile.query)
                    scroll.held = scroll.height;
                tile.query = text;
            }
            onAccepted: if (text) panel.cards()[0]?.press(Qt.LeftButton)
            Keys.onDownPressed: panel.cards()[0]?.forceActiveFocus()
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && !!text
            Keys.onEscapePressed: text = ""
            background: Rectangle {
                radius: 9
                color: Qt.alpha(tile.host.ink, search.activeFocus ? 0.08 : 0.05)
                border.color: search.activeFocus ? Qt.alpha(tile.host.accent, 0.8) : "transparent"
            }
            LineIcon {
                x: 11
                anchors.verticalCenter: parent.verticalCenter
                width: 13
                height: 13
                name: "search"
                color: tile.muted
            }
        }
        ScrollView {
            id: scroll
            property real held: 0
            visible: tile.entries.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: tile.query ? held : sections.implicitHeight
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                id: sections
                width: scroll.availableWidth
                spacing: 0
                Repeater {
                    id: groupList
                    // Built only while open: each widget runs its own watchers and processes.
                    model: panel.visible ? tile.groups : []
                    delegate: ColumnLayout {
                        id: group
                        required property var modelData
                        property alias cells: cells
                        // A section whose cards all have nothing to show is left out; each card counts itself in.
                        property int listedCount: 0
                        opacity: listedCount > 0 ? 1 : 0
                        Layout.fillWidth: true
                        Layout.maximumHeight: listedCount > 0 ? -1 : 0
                        Layout.bottomMargin: listedCount > 0 ? 14 : 0
                        clip: true
                        spacing: 7
                        SectionLabel {
                            ink: tile.host.ink
                            title: group.modelData.name
                        }
                        Flow {
                            id: flow
                            Layout.fillWidth: true
                            // Not childrenRect: collapsed cards keep their old place in it.
                            Layout.preferredHeight: implicitHeight
                            spacing: 8
                            // Two buttons per card while arranging: wider cards keep the names whole.
                            readonly property int columns: width < 480 || tile.arranging ? 2 : 3
                            Repeater {
                                id: cells
                                model: group.modelData.entries
                                delegate: WidgetCard {
                                    required property var modelData
                                    entry: modelData
                                    gap: flow.spacing
                                    columns: flow.columns
                                    columnWidth: Math.floor((flow.width - flow.spacing * (flow.columns - 1)) / flow.columns)
                                    onListedChanged: group.listedCount += listed ? 1 : -1
                                    readonly property bool counted: showing && !hiddenByUser
                                    onCountedChanged: tile.showingCount += counted ? 1 : -1
                                    Component.onDestruction: {
                                        if (listed) group.listedCount--;
                                        if (counted) tile.showingCount--;
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Text {
                parent: scroll
                anchors.centerIn: parent
                width: parent.width - 40
                visible: !!tile.query && !tile.groups.some((_, index) => (groupList.itemAt(index)?.listedCount ?? 0) > 0)
                text: "No widget matches “" + tile.query.trim() + "”"
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: tile.muted
                font.pixelSize: 13
            }
        }
        Text {
            Layout.fillWidth: true
            visible: !!tile.omarchyShell && !tile.query && !tile.arranging && !tile.showingCount
            text: !tile.entries.length ? "Omarchy's bar has no widgets to show here. Add some to the bar and they appear in this panel."
                : "Every widget is hidden or has nothing to show right now. Use the pencil above to choose what appears."
            textFormat: Text.PlainText
            color: tile.muted
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
    }
}
