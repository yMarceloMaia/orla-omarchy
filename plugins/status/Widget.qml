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
    // In the Slim layout the dock is a bar: Omarchy's widgets sit on it as on their own, and open from it.
    readonly property bool inline: host.slim === true && !!omarchyShell && host.preference("slimInline", true) === true
    readonly property bool ownsSlim: inline
    readonly property var inlineEntries: inline && host.coveredBarWidgets ? Status.inline(omarchyShell?.barConfig?.layout || {}, registry?.widgets, host.coveredBarWidgets, hiddenIds) : []
    // In the other layouts, the ones chosen for it stand beside the button, as far as there is room to spare. They never
    // make the rest of the dock smaller: the last chosen are the first to stay in the panel.
    readonly property var onDock: host.preference("onDock", [])
    readonly property var dockEntries: host.slim === true || !omarchyShell ? [] : Status.chosen(entries, onDock)
    readonly property bool hostsBar: dockEntries.length > 0
    readonly property real stripZoom: Math.max(1, Math.min(1.25, host.edge / 36))
    readonly property real stripLength: {
        let sum = 0;
        for (let index = 0; index < slots.count; index++) sum += hostsBar && slots.itemAt(index)?.fits ? slots.itemAt(index).length : 0;
        return sum > 0 ? sum + 6 : 0;
    }
    // Each of Omarchy's widgets is a piece of the dock on its own, to be dragged on its own. The toggles are one piece,
    // as they are one widget on the bar. What is left here is the button that opens the panel.
    readonly property var slimPieces: {
        const out = [];
        if (!inline) return out;
        for (let index = 0; index < slots.count; index++) {
            const slot = slots.itemAt(index);
            if (!slot) continue;
            const last = out[out.length - 1];
            if (last?.id === slot.piece) last.size += slot.length;
            else out.push({id: slot.piece, size: slot.length, tight: true, home: slot.modelData.region});
        }
        return out;
    }
    implicitWidth: host.edge + (host.vertical ? 0 : stripLength)
    implicitHeight: host.edge + (host.vertical ? stripLength : 0)
    padding: inline ? 0 : 5
    focusPolicy: inline ? Qt.NoFocus : Qt.StrongFocus
    Accessible.name: Tr.t("Status center")
    HoverHandler { enabled: !tile.inline; cursorShape: Qt.PointingHandCursor }
    onClicked: if (!inline) panel.visible = !panel.visible
    // Counted once per dock: the toggles need to know what is on while they are in sight.
    property bool countedInline: false
    function countInline(on) {
        if (countedInline === on || !host.service) return;
        countedInline = on;
        host.service.inlines += on ? 1 : -1;
    }
    onInlineChanged: closePopout()
    readonly property bool inSight: inline || hostsBar
    onInSightChanged: countInline(inSight)
    Component.onCompleted: countInline(inSight)
    Component.onDestruction: countInline(false)
    function onStrip(id) {
        for (let index = 0; index < slots.count; index++)
            if (slots.itemAt(index)?.entry.id === id) return slots.itemAt(index).fits && slots.itemAt(index).showing;
        return false;
    }
    // Every copy of a bar widget here, as the bar answers for its own.
    function widgetsOf(id) {
        const out = panel.widgetsOf(id);
        for (let index = 0; index < slots.count; index++) {
            const slot = slots.itemAt(index);
            if (slot?.widget && slot.entry.widget === id)
                out.push(slot.widget);
        }
        return out;
    }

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

    // What the dock shows as a tooltip for the bar widget under the pointer.
    Item {
        id: tooltip
        property Item target: null
        property string text
        readonly property bool hovered: !!target && !!text
        parent: target ?? tile
        anchors.fill: parent
        Accessible.name: text
        function show(item, words) {
            tile.host.tip(tooltip, false);
            target = item;
            text = words;
            if (hovered) tile.host.tip(tooltip, true);
        }
    }

    // Beside the button rather than in it: a button keeps the pointer from what lies outside its own bounds, and these
    // go all over the dock.
    Item {
        parent: tile.inline ? tile.host.pieceLayer ?? tile : tile
        anchors.fill: parent
        z: 1
        visible: tile.inSight
        Repeater {
            id: slots
            // Keeps the widgets that stay when others come and go: each has watchers of its own to start.
            model: ScriptModel {
                objectProp: "key"
                values: tile.inline ? tile.inlineEntries : tile.dockEntries
            }
            BarSlot {
                id: slot
                required property var modelData
                required property int index
                readonly property string piece: modelData.toggle ? "bar:" + modelData.widget : "bar:" + modelData.id
                readonly property real zoom: tile.inline ? 1 : tile.stripZoom
                readonly property real length: showing ? (vertical ? height : width) * zoom : 0
                // Whether it still has a place in the room there is, after those chosen before it.
                readonly property real before: {
                    let sum = 0;
                    for (let at = 0; at < index; at++) sum += slots.itemAt(at)?.length ?? 0;
                    return sum;
                }
                readonly property bool fits: tile.inline || before + length + 6 <= tile.host.room
                scale: zoom
                transformOrigin: Item.TopLeft
                opacity: fits ? 1 : 0
                enabled: fits
                // Past the toggles of the same piece that show before it.
                readonly property real inset: {
                    let start = 0;
                    for (let at = index - 1; at >= 0 && slots.itemAt(at)?.piece === piece; at--) start += slots.itemAt(at).length;
                    return start;
                }
                property var spot: null
                Component.onCompleted: {
                    // In a strip they move with the button they stand beside.
                    if (!tile.inline) return;
                    spot = tile.host.pieceSpot.createObject(slot, {piece, item: slot});
                    tile.host.pieceGrab.createObject(slot, {piece});
                }
                readonly property real along: tile.inline ? (spot?.at ?? 0) - tile.host.pieceLayerStart + inset : tile.host.edge + before
                x: vertical ? (parent.width - width * zoom) / 2 : along
                y: vertical ? along : (parent.height - height * zoom) / 2
                center: tile
                entry: modelData
                position: tile.host.vertical ? (tile.host.leftEdge ? "left" : "right") : tile.host.topEdge ? "top" : "bottom"
                thickness: tile.host.extent
                vertical: tile.host.vertical
                foreground: tile.inline ? Commons.Color.bar.text : tile.host.flatTiles ? tile.host.dockInk : tile.host.ink
                pollInterval: 15000
                onHinted: (target, text) => tooltip.show(target, text)
            }
        }
    }

    contentItem: Item {
        ToolButton {
            id: more
            visible: tile.inline
            width: tile.host.edge
            height: tile.host.edge
            padding: 0
            hoverEnabled: true
            Accessible.name: Tr.t("Status center")
            onHoveredChanged: tile.host.tip(more, hovered)
            onClicked: panel.visible = !panel.visible
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                radius: 3
                color: Qt.alpha(Commons.Color.bar.text, more.hovered ? 0.1 : 0)
                border.width: more.visualFocus ? 1 : 0
                border.color: Commons.Color.accent
            }
            contentItem: Item {
                LineIcon {
                    anchors.centerIn: parent
                    width: 13
                    height: 13
                    name: "sliders"
                    color: panel.visible ? Commons.Color.accent : Commons.Color.bar.text
                }
            }
        }
        LineIcon {
            visible: !tile.inline
            // In the middle of the first square, with the strip after it.
            x: (tile.host.edge - width) / 2 - tile.padding
            y: (tile.host.edge - height) / 2 - tile.padding
            width: Math.round(tile.host.edge * 0.42)
            height: width
            name: "sliders"
            color: panel.visible ? tile.host.accent : tile.host.ink
        }
    }
    background: TileFace {
        visible: !tile.inline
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

    // Defined here rather than in the slot: it has to work until the slot's widget is gone.
    readonly property Component barApi: Component {
        PluginBarApi {
            property var slot: null
            // Widgets lay themselves out by barSize, so that is the bar's real one. Omarchy's panels ask here first how
            // far from the screen's edge to open.
            function barSizeFor(screenName) { return slot?.thickness ?? 0; }
        }
    }

    // The shell a bar widget calls into. Orla's own plugin API may not open another plugin's panel
    // (the menu, the audio panel from the microphone, Wi-Fi QR, speed test), so those go through
    // the shell's IPC, which any session command can use; everything else is Orla's API as it is.
    readonly property QtObject widgetShell: QtObject {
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
        readonly property bool pinned: tile.pinned.includes(entry.id)
        readonly property bool hiddenByUser: tile.hiddenIds.includes(entry.id)
        readonly property bool chosen: tile.onDock.includes(entry.id)
        readonly property alias widget: holder.widget
        readonly property alias api: holder.api
        readonly property alias showing: holder.showing
        readonly property bool listed: (tile.arranging || showing && !hiddenByUser) && Status.matches(entry, live, tile.query)
        readonly property var targets: showing ? tile.buttons(widget, 0, []) : []
        readonly property var target: targets.length === 1 ? targets[0] : null
        readonly property bool alert: targets.some(each => each.active === true && each.useActiveColor !== false)
        readonly property bool open: !!tile.popoutOwner && tile.popoutApi === api
        readonly property bool on: !!entry.toggle && target?.effectiveActive === true
        readonly property string live: entry.toggle ? (target ? Tr.t(Status.state(entry, on, target.tooltipText)) : "") : Status.live(targets.map(each => each.tooltipText), entry.name)
        // The tooltip of the icon under the pointer, for widgets with several.
        property string hint: ""
        function press(button) {
            if (tile.arranging || !target)
                return;
            target.triggerPress(button);
            holder.settle();
        }
        // Collapsed rather than hidden: an item inside a hidden parent reports itself hidden too,
        // and the widget's own visibility is what decides whether it shows.
        clip: true
        opacity: !listed ? 0 : tile.arranging && (hiddenByUser || !showing) ? 0.55 : 1
        readonly property int span: Status.span(showing ? holder.width : 0, columnWidth, gap, columns)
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
        BarSlot {
            id: holder
            center: tile
            entry: chip.entry
            wanted: !chip.hiddenByUser || tile.arranging
            position: tile.barSide
            thickness: tile.barThickness
            // A card has room for every icon of the tray.
            trayOpen: chip.entry.widget === "omarchy.tray"
            pollInterval: panel.visible ? 3000 : 0
            enabled: !tile.arranging
            onHinted: (target, text) => chip.hint = text
            x: 10 + Math.max(0, (30 - width) / 2)
            anchors.verticalCenter: parent.verticalCenter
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
                text: tile.arranging && chip.chosen && !tile.inline ? (tile.onStrip(chip.entry.id) ? Tr.t("On the dock") : Tr.t("On the dock when there is room")) : tile.arranging && chip.hiddenByUser ? Tr.t("Hidden") : tile.arranging && !chip.showing ? Tr.t("Nothing to show right now") : chip.hint || chip.live || chip.entry.description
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
                tip: chip.pinned ? Tr.t("Unpin") : Tr.t("Pin to the top")
                focusPolicy: Qt.NoFocus
                onClicked: tile.host.savePreference("pinned", Status.toggled(tile.pinned, chip.entry.id))
            }
            IconButton {
                // The Slim dock already shows them all.
                visible: tile.arranging && !tile.inline
                implicitWidth: 24
                implicitHeight: 24
                ink: tile.host.ink
                tone: tile.host.accent
                primary: chip.chosen
                glyph: "dock"
                tip: chip.chosen ? Tr.t("Take off the dock") : Tr.t("Show on the dock")
                focusPolicy: Qt.NoFocus
                onClicked: tile.host.savePreference("onDock", Status.toggled(tile.onDock, chip.entry.id))
            }
            IconButton {
                visible: tile.arranging
                implicitWidth: 24
                implicitHeight: 24
                ink: tile.host.ink
                glyph: chip.hiddenByUser ? "eye-off" : "eye"
                tip: chip.hiddenByUser ? Tr.t("Show in the status center") : Tr.t("Hide from the status center")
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
        title: Tr.t("Status center")
        subtitle: !tile.omarchyShell ? Tr.t("Needs Orla running as an Omarchy shell plugin")
            : tile.arranging ? tile.inline ? Tr.t("Pin what you use most and hide the rest") : Tr.t("Pin, hide, or put widgets on the dock")
            : Tr.n(tile.showingCount, "1 widget from Omarchy's bar", "%1 widgets from Omarchy's bar")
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
            label: tile.arranging ? Tr.t("Done") : ""
            tip: Tr.t("Choose widgets")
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
            placeholderText: Tr.t("Search")
            placeholderTextColor: Qt.alpha(tile.host.ink, 0.5)
            color: tile.host.ink
            selectByMouse: true
            font.family: Qt.application.font.family
            font.pixelSize: 13
            Accessible.name: Tr.t("Search widgets")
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
                            title: Tr.t(group.modelData.name)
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
                text: Tr.t("No widget matches “%1”").arg(tile.query.trim())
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
            text: !tile.entries.length ? Tr.t("Omarchy's bar has no widgets to show here. Add some to the bar and they appear in this panel.")
                : Tr.t("Every widget is hidden or has nothing to show right now. Use the pencil above to choose what appears.")
            textFormat: Text.PlainText
            color: tile.muted
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
    }
}
