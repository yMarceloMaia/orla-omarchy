import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../components"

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
    readonly property var categoryOrder: ["Network", "Audio", "System", "Status", "AI", "Info", "Media", "Time", "Files", "Utilities", "Compositor"]
    readonly property var entries: {
        const layout = omarchyShell?.barConfig?.layout || {};
        const order = ["left", "leftEnd", "centerBegin", "center", "centerEnd", "rightBegin", "right"];
        const sections = order.filter(key => key in layout).concat(Object.keys(layout).filter(key => !order.includes(key)));
        const out = [];
        for (const section of sections) {
            for (const entry of layout[section] || []) {
                const id = typeof entry === "string" ? entry : entry?.id;
                if (!id || covered.includes(id) || /workspaces$/.test(id) || !registry?.widgets?.[id])
                    continue;
                const meta = registry.widgets[id].metadata || {};
                out.push({id, settings: typeof entry === "string" ? ({}) : entry,
                          name: meta.displayName || meta.name || id, category: meta.category || "Other"});
            }
        }
        return out;
    }
    // The entries grouped by category, in a fixed order of categories and the bar's order within each.
    readonly property var groups: {
        const byCategory = {};
        for (const entry of entries)
            (byCategory[entry.category] = byCategory[entry.category] || []).push(entry);
        const names = Object.keys(byCategory).sort((a, b) => {
            const ia = categoryOrder.indexOf(a), ib = categoryOrder.indexOf(b);
            return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib) || a.localeCompare(b);
        });
        return names.map(name => ({name, entries: byCategory[name]}));
    }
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

    // The press a click anywhere on a widget's cell makes: its own button's, as if clicked there.
    function pressTarget(item, depth) {
        if (!item || depth > 6)
            return null;
        if (typeof item.triggerPress === "function")
            return item;
        for (const child of item.children || []) {
            const found = pressTarget(child, depth + 1);
            if (found)
                return found;
        }
        return null;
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
    }

    Component {
        id: barApiComponent
        PluginBarApi {}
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
        function firstPartyServiceFor(id) { return base?.firstPartyServiceFor(id) ?? null; }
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

    // A bar widget in a chip of its own, given a bar API the way Omarchy's bar gives it one.
    component BarWidgetHost: Rectangle {
        id: chip
        required property var entry
        readonly property var registryEntry: tile.registry?.widgets?.[entry.id] ?? null
        readonly property bool firstParty: entry.id.startsWith("omarchy.")
        // A widget with nothing to show (an indicator that is off, a device that is not plugged in) stays out.
        readonly property bool showing: !!loader.item && loader.item.visible !== false && (loader.item.implicitWidth ?? 0) > 3
        property var api: null
        // Collapsed rather than hidden: an item inside a hidden parent reports itself hidden too,
        // and the widget's own visibility is what decides whether it shows.
        clip: true
        opacity: showing ? 1 : 0
        width: showing ? Math.max(92, (loader.item?.implicitWidth ?? 0) + 16) : 0
        height: showing ? Style.bar.sizeHorizontal + 34 : 0
        radius: 10
        color: Qt.alpha(tile.host.ink, chipHover.hovered ? 0.08 : 0.045)
        // A HoverHandler sets the cursor here, as elsewhere in Orla: a MouseArea only does while it tracks hover.
        HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
        Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 6
            text: chip.entry.name
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: Qt.alpha(tile.host.ink, 0.62)
            font.pixelSize: 11
        }
        Component.onCompleted: {
            api = barApiComponent.createObject(chip, {
                pluginId: entry.id,
                moduleName: entry.id,
                shell: widgetShell,
                foreground: tile.host.ink,
                barForeground: tile.host.ink,
                background: tile.host.background,
                urgent: Commons.Color.bar.active,
                fontFamily: Style.font.family,
                vertical: false,
                _run: command => Util.execDetached(command),
                _requestPopout: owner => tile.requestPopout(chip.api, owner),
                _releasePopout: owner => tile.releasePopout(chip.api, owner),
                _moduleWidgets: id => id === entry.id && loader.item ? [loader.item] : []
            });
            api.position = Qt.binding(() => tile.barSide);
            api.barSize = Qt.binding(() => tile.barThickness);
            api.activePopout = Qt.binding(() => tile.popoutApi === chip.api ? tile.popoutOwner
                : (tile.popoutOwner ? chip.api.foreignPopoutMarker : null));
            loader.active = true;
        }
        // The whole cell takes the click, not only the icon: it goes to the widget's own button.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: mouse => tile.pressTarget(loader.item, 0)?.triggerPress(mouse.button)
            onWheel: wheel => tile.pressTarget(loader.item, 0)?.wheelMoved(wheel.angleDelta.y)
        }
        Loader {
            id: loader
            active: false
            anchors.horizontalCenter: parent.horizontalCenter
            y: 6
            width: item?.implicitWidth ?? 0
            height: Style.bar.sizeHorizontal
            sourceComponent: chip.registryEntry?.component ?? null
            onLoaded: {
                const target = item;
                if ("fixedEdge" in target) target.fixedEdge = "center";
                if ("bar" in target) target.bar = chip.api;
                if ("moduleName" in target) target.moduleName = chip.entry.id;
                if ("settings" in target) target.settings = chip.entry.settings;
            }
        }
    }

    DockPanel {
        id: panel
        tile: tile
        host: tile.host
        fullSurface: true
        preferredWidth: 520
        maxHeight: 600
        title: "Status"
        subtitle: !tile.omarchyShell ? "Needs Orla running as an Omarchy shell plugin"
            : "Widgets from Omarchy's bar"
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
        onDismissed: {
            tile.closePopout();
            if (tile.host.service && tile.host.service.openOn === tile.screenName)
                tile.host.service.openOn = "";
        }

        ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: Math.min(sections.implicitHeight, 470)
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                id: sections
                width: scroll.availableWidth
                spacing: 14
        Repeater {
            // Built only while open: each widget runs its own watchers and processes.
            model: panel.visible ? tile.groups : []
            delegate: ColumnLayout {
                id: group
                required property var modelData
                // A category whose widgets all have nothing to show is left out; each cell counts itself in.
                property int showingCount: 0
                opacity: showingCount > 0 ? 1 : 0
                Layout.fillWidth: true
                Layout.maximumHeight: showingCount > 0 ? -1 : 0
                clip: true
                spacing: 6
                SectionLabel {
                    ink: tile.host.ink
                    title: group.modelData.name
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.preferredHeight: childrenRect.height
                    spacing: 6
                    Repeater {
                        id: cells
                        model: group.modelData.entries
                        delegate: BarWidgetHost {
                            required property var modelData
                            entry: modelData
                            onShowingChanged: group.showingCount += showing ? 1 : -1
                            Component.onDestruction: if (showing) group.showingCount--
                        }
                    }
                }
            }
        }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: !!tile.omarchyShell && !tile.entries.length
            text: "Omarchy's bar has no widgets to show here."
            textFormat: Text.PlainText
            color: Qt.alpha(tile.host.ink, 0.66)
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }
    }
}
