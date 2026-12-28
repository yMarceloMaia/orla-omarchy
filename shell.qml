import QtQuick
import qs.Commons as Commons
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "DockFit.js" as DockFit
import "SlimLayout.js" as SlimLayout
import "IslandLayout.js" as IslandLayout
import "Monitors.js" as Monitors
import "Badges.js" as Badges
import "components"

// Orla as a service plugin of the Omarchy shell: it runs in that shell's Quickshell process,
// which creates this root without a visual parent. Its windows are its own layer surfaces.
Item {
    id: root
    // The CLI bundled with the plugin, not whichever `orla` is on PATH.
    readonly property string helper: decodeURIComponent(Qt.resolvedUrl("orla").toString().replace(/^file:\/\//, ""))
    // Omarchy injects a scoped plugin API and a public snapshot of the bar widgets.
    property var shell: null
    property var barWidgetRegistry: null
    // Register layer rules without changing the user's dock or bar preferences.
    Component.onCompleted: Quickshell.execDetached([helper, "plugin-start"])
    // Independent notifications keep unrelated bindings stable on focus/title changes.
    readonly property QtObject state: QtObject {
        property var cfg: ({ pins: [], size: 46, auto: true, zoom: true, position: "bottom", folders: [] })
        property var clients: []
        property var monitors: []
        property var workspaces: []
        property var plugins: []
        property var visuals: ({})
        property var recent: []
        property var profiles: []
        property var active: null
    }
    ListModel { id: plugins; dynamicRoles: true }
    property string catalogSignature: ""
    property var services: ({})
    function syncPlugins(catalog) {
        const saved = Array.isArray(cfg.widgetOrder) ? cfg.widgetOrder : [];
        const order = [...new Set(saved)];
        const ordered = [
            ...order.map(id => catalog.find(plugin => plugin.pluginId === id)).filter(Boolean),
            ...catalog.filter(plugin => !order.includes(plugin.pluginId))
        ];
        const signature = JSON.stringify(ordered);
        if (signature === catalogSignature) return;
        catalogSignature = signature;
        for (let i = 0; i < ordered.length; ++i) {
            const plugin = ordered[i];
            let j = i;
            while (j < plugins.count && plugins.get(j).pluginId !== plugin.pluginId) ++j;
            if (j === plugins.count) plugins.insert(i, plugin);
            else {
                if (j !== i) plugins.move(j, i, 1);
                plugins.set(i, plugin);
            }
        }
        if (plugins.count > ordered.length) plugins.remove(ordered.length, plugins.count - ordered.length);
    }
    function saveWidgetOrder(visibleIds, from, to) {
        if (from === to)
            return;
        const reordered = visibleIds.slice();
        reordered.splice(to, 0, reordered.splice(from, 1)[0]);
        // Keep disabled plugins in their previous slots.
        const order = [];
        let next = 0;
        for (let i = 0; i < plugins.count; ++i) {
            const id = plugins.get(i).pluginId;
            order.push(visibleIds.includes(id) ? reordered[next++] : id);
        }
        set("widgetOrder", order);
        syncPlugins(state.plugins || []);
    }
    function pluginEnabled(setting, fallback) { return Monitors.anywhere(cfg, setting, fallback); }
    Instantiator {
        model: plugins
        delegate: Loader {
            id: serviceLoader
            required property string pluginId
            required property string serviceUrl
            required property string setting
            required property bool defaultOn
            property var memory: ({})
            readonly property var cfg: root.cfg
            readonly property var services: root.services
            readonly property string helper: root.helper
            readonly property var omarchyShell: root.shell
            readonly property var barWidgetRegistry: root.barWidgetRegistry
            active: !!serviceUrl && root.pluginEnabled(setting, defaultOn)
            onServiceUrlChanged: setSource(serviceUrl, {host: serviceLoader})
            onItemChanged: {
                const next = Object.assign({}, root.services);
                if (item) next[pluginId] = item;
                else delete next[pluginId];
                root.services = next;
            }
        }
    }
    property var lastPlacement: ({})
    property string overviewMonitor: ""
    property int overviewWorkspace: 0
    signal overviewSelected(string monitor, string address)
    signal windowMinimized(var client)
    property var cfg: state.cfg
    // What the monitors share, and what each goes by.
    readonly property DockLook look: DockLook {
        cfg: root.cfg
        visuals: root.state.visuals
    }
    // The region of Omarchy's bar a widget of it sits in.
    function barRegion(id) {
        for (const [section, entries] of Object.entries(shell?.barConfig?.layout ?? {}))
            if (id && Array.isArray(entries) && entries.some(entry => (entry?.id ?? entry) === id))
                return /^left/.test(section) ? "left" : /^center/.test(section) ? "center" : "right";
        return id === "omarchy.workspaces" ? "left" : id === "omarchy.clock" ? "center" : "right";
    }
    // Shows where the islands can be split and joined, until it is turned off.
    property bool arranging: false
    // The watcher takes the dock's requests too: it is Python already running, where a new one would add its start-up
    // time to every click.
    function cmd(...args) {
        if (watcher.running)
            watcher.write(JSON.stringify(args) + "\n");
        else
            Quickshell.execDetached([helper, ...args]);
    }
    // A setting takes effect at once and is saved behind it. Until the file agrees, snapshots taken earlier do not
    // undo it. Without a watcher it waits here for the next one.
    property var pendingSettings: ({})
    function set(key, v) {
        pendingSettings[key] = v;
        state.cfg = Object.assign({}, state.cfg, {[key]: v});
        if (watcher.running)
            cmd("set", key, JSON.stringify(v));
    }
    // For one monitor, where the setting can differ between them, and for all of them otherwise.
    function setFor(monitor, key, v) {
        if (monitor && Monitors.canDiffer(key)) set("monitors", Monitors.changed(cfg, monitor, key, v));
        else set(key, v);
    }
    function withPending(saved) {
        for (const key of Object.keys(pendingSettings))
            if (JSON.stringify(saved[key]) === JSON.stringify(pendingSettings[key]))
                delete pendingSettings[key];
        return Object.assign({}, saved, pendingSettings);
    }
    readonly property var appsById: {
        const index = new Map();
        for (const app of DesktopEntries.applications.values)
            if (!index.has(app.id)) index.set(app.id, app);
        return index;
    }
    function appFor(id) {
        return appsById.get(id) || DesktopEntries.heuristicLookup(id);
    }
    function newWindow(app) {
        if (!app)
            return;
        const action = app.actions.find(a => /^(new[-_ ]?window|open[-_ ]?new[-_ ]?window)$/i.test(a.id));
        if (action)
            action.execute();
        else
            app.execute();
    }
    function entry(c) {
        return DesktopEntries.heuristicLookup(c.initialClass || c.class);
    }
    function key(c) {
        let e = entry(c);
        return e ? e.id : c.class;
    }
    // Notifications waiting for each app: those that arrived since it last had the focus. Omarchy writes the files; they
    // are only read here.
    property var liveNotifications: []
    property var pastNotifications: []
    property var lastSeen: ({})
    readonly property real badgesSince: Date.now() / 1000
    readonly property string activeKey: {
        const window = state.clients.find(c => c.address === state.active);
        return window ? key(window) : "";
    }
    property string leftKey: ""
    onActiveKeyChanged: {
        const now = Date.now() / 1000;
        const next = Object.assign({}, lastSeen);
        for (const seen of [leftKey, activeKey]) if (seen) next[seen] = now;
        leftKey = activeKey;
        lastSeen = next;
    }
    readonly property var unread: {
        const rows = [...pastNotifications, ...liveNotifications];
        if (cfg.badges === false || !rows.length) return {};
        const apps = [...new Set([...(cfg.pins ?? []), ...state.clients.map(c => key(c))])].map(id => {
            const app = appFor(id);
            return {key: id, name: app?.name, icon: app?.icon, command: app?.execString};
        });
        const counts = Badges.count(rows, apps, lastSeen, badgesSince);
        delete counts[activeKey];
        return counts;
    }
    component NotificationFile: FileView {
        required property string name
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/notifications/" + name + ".json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoadFailed: awaited.start()
    }
    // Omarchy makes each file with its first notification, and one that is not there cannot be watched.
    Timer {
        id: awaited
        interval: 20000
        onTriggered: {
            for (const file of [liveFile, pastFile])
                if (!file.loaded) file.reload();
        }
    }
    NotificationFile { id: liveFile; name: "live"; onLoaded: root.liveNotifications = Badges.parse(text()) }
    NotificationFile { id: pastFile; name: "history"; onLoaded: root.pastNotifications = Badges.parse(text()) }
    // The nth app of a monitor's dock, for keyboard shortcuts (`orla app 3`).
    signal appRequested(string monitor, int number)
    IpcHandler {
        target: "orla-dock"
        function app(monitor: string, number: int): void { root.appRequested(monitor, number); }
    }
    Process {
        id: watcher
        command: [root.helper, "watch", "--delta", "--commands", "--profiles"]
        stdinEnabled: true
        running: true
        onStarted: {
            for (const key of Object.keys(root.pendingSettings))
                root.cmd("set", key, JSON.stringify(root.pendingSettings[key]));
        }
        stdout: SplitParser {
            onRead: data => {
                const previous = root.state.clients;
                const next = JSON.parse(data);
                if (next.rejected) {
                    delete root.pendingSettings[next.rejected];
                    delete next.rejected;
                }
                for (const field of Object.keys(next))
                    root.state[field] = field === "cfg" ? root.withPending(next.cfg) : next[field];
                if (next.plugins || next.cfg)
                    root.syncPlugins(root.state.plugins);
                if (!next.clients) return;
                const parked = new Set(next.clients.filter(w => w.parked).map(w => w.address));
                for (const address of Object.keys(root.lastPlacement))
                    if (!parked.has(address)) delete root.lastPlacement[address];
                if (!previous.length || !parked.size) return;
                const byAddress = new Map(previous.map(w => [w.address, w]));
                for (const window of next.clients) {
                    const old = byAddress.get(window.address);
                    if (old && !old.parked && window.parked) {
                        root.lastPlacement[window.address] = old;
                        if (root.look.motion && !(root.cfg.grassfieldTransitions && window.workspace.name === "special:minimized"))
                            root.windowMinimized(old);
                    }
                }
            }
        }
        onExited: retry.restart()
    }
    Timer {
        id: retry
        interval: 1500
        onTriggered: watcher.running = true
    }
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: panel
            required property var modelData
            screen: modelData
            property var monitor: root.state.monitors.find(m => m.name === modelData.name)
            DockLook {
                id: look
                readonly property string monitor: panel.modelData.name
                readonly property bool own: Monitors.customized(root.cfg, monitor)
                cfg: Monitors.merged(root.cfg, monitor)
                visuals: root.state.visuals
                preview: settingsLoader.item?.visible && (settingsLoader.item.monitor || (own ? "" : monitor)) === monitor ? settingsLoader.item : null
                // A dock with settings of its own keeps what is changed on it to itself.
                function set(key, v) { root.setFor(own ? monitor : "", key, v); }
            }
            WindowTransition {
                id: transition
                screen: panel.screen
                accent: look.focusAccent
                verticalDock: panel.vertical
                edge: look.cfg.position || "bottom"
                style: look.cfg.windowEffect || "swoop"
                armed: look.motion && !panel.fullscreen
                onRestoreReady: address => root.cmd("focus", address)
            }
            Connections {
                target: root
                function onAppRequested(monitor, number) {
                    if (panel.screen.name !== monitor) return;
                    const key = panel.displayedItems.apps[number - 1];
                    if (key) appTiles.children.find(item => item.modelData === key && item.app !== undefined)?.activateApp();
                }
                function onWindowMinimized(client) { panel.animateWindow(client, false); }
                function onOverviewSelected(monitor, address) {
                    if (panel.screen.name === monitor)
                        panel.requestWindow("focus", address);
                }
            }
            function requestWindow(action, ...addresses) {
                if (look.motion && (action === "cycle" || action === "focus")) {
                    for (const address of addresses) {
                        const parked = root.state.clients.find(w => w.address === address && w.parked);
                        if (!parked) continue;
                        if (transition.pendingAddress === address) return;
                        const saved = root.lastPlacement[address];
                        const geometry = saved || Object.assign({}, parked, { workspace: {id: parked.origin}, monitor: panel.monitor?.id });
                        try {
                            if (animateWindow(geometry, true, parked.workspace.name === "special:minimized")) return;
                        } catch (error) {
                            console.warn("Orla window transition:", error);
                        }
                        root.cmd("focus", address);
                        return;
                    }
                }
                const minimizing = action === "minimize" || (action === "cycle" && addresses.length === 1 && addresses[0] === root.state.active);
                if (look.motion && minimizing && addresses.length) {
                    const client = root.state.clients.find(w => w.address === addresses[0] && !w.parked);
                    const mon = panel.monitor;
                    if (client?.at && client?.size && mon && client.monitor === mon.id &&
                        client.workspace.id === mon.activeWorkspace.id && !panel.fullscreen) {
                        if (look.cfg.grassfieldTransitions && animateWindow(client, false, true)) return;
                        const geometry = Qt.rect(client.at[0] - mon.x, client.at[1] - mon.y,
                                                client.size[0], client.size[1]);
                        transition.prepare(client.address, () => root.cmd("minimize", client.address), geometry);
                        return;
                    }
                }
                root.cmd(action, ...addresses);
            }
            function animateWindow(client, restored, useGrassfield = false) {
                const mon = panel.monitor;
                if (!mon || panel.fullscreen || client.monitor !== mon.id ||
                    client.workspace.id !== mon.activeWorkspace.id || !client.size || !client.at) return;
                const key = root.key(client);
                const tile = appTiles.children.find(item => item.modelData === key && item.app !== undefined);
                if (!tile || client.size[0] <= 0 || client.size[1] <= 0) return;
                const center = tile.mapToItem(panel.contentItem, tile.width / 2, tile.height / 2);
                const cx = panel.vertical ? (look.cfg.position === "left" ? panel.extent / 2 : panel.screen.width - panel.extent / 2)
                                          : (panel.screen.width - panel.width) / 2 + center.x;
                const cy = panel.vertical ? (panel.screen.height - panel.height) / 2 + center.y : panel.top ? panel.inset + panel.extent / 2 : panel.screen.height - panel.extent / 2;
                const edge = panel.iconSize;
                if (useGrassfield && look.cfg.grassfieldTransitions) {
                    root.cmd("grassfield-window", restored ? "focus" : "minimize", client.address,
                             String(Math.round(mon.x + cx - edge / 2)), String(Math.round(mon.y + cy - edge / 2)),
                             String(edge), String(edge));
                    return true;
                }
                transition.play(Qt.rect(client.at[0] - mon.x, client.at[1] - mon.y, client.size[0], client.size[1]),
                                Qt.rect(cx - edge / 2, cy - edge / 2, edge, edge),
                                Quickshell.iconPath(tile.app?.icon || "application-x-executable", true), restored, client.address);
                return true;
            }
            property var wins: root.state.clients.filter(c => monitor && c.origin === monitor.activeWorkspace.id).sort((a, b) => a.address.localeCompare(b.address))
            readonly property bool vertical: look.cfg.position === "left" || look.cfg.position === "right"
            readonly property bool top: look.cfg.position === "top"
            // What already sits between the dock and the top of the screen, such as Omarchy's bar: the compositor puts
            // the dock below it. The space reserved there includes the dock's own, unless it hides.
            readonly property int inset: top ? Math.max(0, (monitor?.reserved?.[1] ?? 0) - exclusiveZone) : 0
            // From the edge of the screen to where panels and menus open.
            readonly property int reach: inset + extent
            readonly property int displayedWorkspace: monitor?.specialWorkspace?.id || monitor?.activeWorkspace?.id || 0
            readonly property bool fullscreen: !!monitor && root.state.clients.some(c => c.mapped && !c.hidden && c.workspace.id === displayedWorkspace && (c.fullscreen & 2) !== 0)
            visible: !fullscreen
            onFullscreenChanged: if (fullscreen) {
                tipTarget = null;
                endDrag();
                widgetDrag = null;
                pieceDrag = null;
                islandDrag = null;
                menu.close();
                overflowMenu.close();
            }
            property bool shown: !fullscreen && (dragging !== "" || !!widgetDrag || !!pieceDrag || !!islandDrag || root.arranging && look.segments || !look.cfg.auto || hover.hovered || (previewWindows.length > 0 && !tipDelay.running) || fileDragGrace.running || fileHoverCount > 0 || menu.opened || overflowMenu.opened || widgetTiles.children.some(child => child.keepOpen === true) || stack.opened || resizeSize > 0 || linger.running)
            // Windows worth a preview under the pointer: several to choose from, or one that is out of sight.
            readonly property var previewWindows: tipTarget?.windows?.length > 1 || tipTarget?.windows?.[0]?.parked ? tipTarget.windows : []
            property int fileHoverCount: 0
            property int resizeSize: 0
            readonly property int barExtent: Math.max(22, vertical ? Commons.Style.bar.sizeVertical : Commons.Style.bar.sizeHorizontal)
            readonly property int preferredIconSize: look.slim ? barExtent - 6 : resizeSize || look.cfg.size
            readonly property int iconSize: fit.edge
            property var documents: []
            Process {
                id: docReader
                stdout: StdioCollector {
                    onStreamFinished: {
                        if (menu.visible && docReader.command[2] === panel.selected)
                            panel.documents = text.trim() ? JSON.parse(text) : [];
                    }
                }
            }
            property string stackPath: ""
            readonly property var recentEntries: {
                if (!look.cfg.recentApps) return [];
                const running = new Set(root.state.clients.map(c => root.key(c)));
                const entries = (root.state.recent || []).map(k => root.appFor(k)).filter(Boolean);
                return entries.filter((e, i) => !running.has(e.id) && !look.cfg.pins.includes(e.id) && entries.findIndex(o => o.id === e.id) === i).slice(0, 3);
            }
            property string dragging: ""
            property int dropIndex: -1
            property real dragOffset: 0
            property var widgetDrag: null
            property int widgetDropIndex: -1
            property real widgetDragOffset: 0
            function beginWidgetDrag(source) {
                if (dragging || widgetDrag)
                    return;
                const widgets = [];
                for (let i = 0; i < dockWidgets.count; ++i) {
                    const widget = dockWidgets.itemAt(i);
                    if (widget?.dockWidgetReady) {
                        widgets.push({
                            id: widget.pluginId,
                            start: vertical ? widget.y : widget.x,
                            size: vertical ? widget.height : widget.width
                        });
                    }
                }
                const index = widgets.findIndex(widget => widget.id === source.pluginId);
                if (index < 0 || widgets.length < 2)
                    return;
                tipTarget = null;
                widgetDropIndex = index;
                widgetDragOffset = 0;
                widgetDrag = {source, widgets, index};
            }
            function updateWidgetDrag(source, translation) {
                if (widgetDrag?.source !== source)
                    return;
                const target = DockFit.widgetDrop(widgetDrag.widgets, widgetDrag.index, vertical ? translation.y : translation.x);
                widgetDropIndex = target.index;
                widgetDragOffset = target.offset;
            }
            function widgetShift(id) {
                if (!widgetDrag)
                    return 0;
                const from = widgetDrag.index;
                const index = widgetDrag.widgets.findIndex(widget => widget.id === id);
                if (index < 0)
                    return 0;
                if (index === from)
                    return widgetDragOffset;
                const step = widgetDrag.widgets[from].size + widgetTiles.spacing;
                return index > from && index <= widgetDropIndex ? -step : index < from && index >= widgetDropIndex ? step : 0;
            }
            function endWidgetDrag(source, point) {
                if (widgetDrag?.source !== source)
                    return;
                const drag = widgetDrag;
                const destination = widgetDropIndex;
                widgetDrag = null;
                if (point && panel.contentItem.contains(point))
                    root.saveWidgetOrder(drag.widgets.map(widget => widget.id), drag.index, destination);
            }
            onVerticalChanged: {
                widgetDrag = null;
                pieceDrag = null;
                islandDrag = null;
            }
            // Slim and Segments spread the dock along the whole edge, in pieces: the apps, each widget and the options
            // button. Slim lays them out in regions like a bar (SlimLayout.js), Segments on islands (IslandLayout.js).
            // The pieces keep their place in the tree and are moved from there to their spot.
            readonly property bool spread: look.slim || look.segments
            readonly property int pieceMargin: 8
            readonly property int pieceLength: vertical ? height : width
            readonly property var pieces: {
                if (!spread) return [];
                const long = item => vertical ? item.height : item.width;
                const out = [{id: "apps", size: long(appGroup), home: "left"}];
                // Read for its changes: it follows widgets coming and going.
                for (let i = 0; i < (widgetBudget ? dockWidgets.count : 0); ++i) {
                    const widget = dockWidgets.itemAt(i);
                    if (!widget?.dockWidgetReady) continue;
                    out.push(...(widget.ownsSlim && widget.item.slimPieces ? widget.item.slimPieces : []));
                    out.push({id: widget.pluginId, size: long(widget), tight: widget.ownsSlim, home: root.barRegion(widget.item.covers?.[0])});
                }
                out.push({id: "settings", size: long(endGroup), home: "right"});
                return out;
            }
            readonly property var slimRegions: SlimLayout.regions(look.cfg.slimLayout, pieces)
            // The piece being dragged: { id, start, size }, how far it has gone, and the layout letting go would give.
            property var pieceDrag: null
            property real pieceDragOffset: 0
            property var pieceDrop: null
            readonly property var pieceStarts: look.slim ? SlimLayout.place(pieceDrag && pieceDrop ? pieceDrop : slimRegions, pieces, pieceLength, pieceMargin, fit.spacing) : islandPlan.starts

            // Known before any size is, since the islands take room from the icons.
            readonly property var pieceIds: {
                if (!look.segments) return [];
                const out = ["apps"];
                for (let i = 0; i < (widgetBudget ? dockWidgets.count : 0); ++i)
                    if (dockWidgets.itemAt(i)?.dockWidgetReady) out.push(dockWidgets.itemAt(i).pluginId);
                return out.concat("settings");
            }
            readonly property var islands: look.segments ? IslandLayout.islands(look.cfg.segmentLayout, pieceIds) : []
            readonly property int islandCount: islands.filter(island => island.items.some(id => pieceIds.includes(id))).length
            readonly property var islandMetrics: ({length: pieceLength, margin: pieceMargin, pad: segmentPad, gap: fit.spacing + segmentBreak - 2 * segmentPad, spacing: fit.spacing + widgetBreak})
            // The island being dragged: { items, index, start, size }, and where it is now.
            property var islandDrag: null
            property real islandDragStart: 0
            readonly property var islandsNow: pieceDrag && pieceDrop ? pieceDrop
                : islandDrag ? IslandLayout.move(islands, pieces, islandMetrics, islandDrag.index, islandDragStart) : islands
            readonly property var islandPlan: look.segments ? IslandLayout.place(islandsNow, pieces, islandMetrics, pieceDrag?.id ?? islandDrag?.items[0]) : ({boxes: [], starts: {}, seams: []})
            function saveIslands(layout, held) {
                piecesLanding.restart();
                look.set("segmentLayout", IslandLayout.fix(layout, pieces, islandMetrics, held));
            }
            function beginIslandDrag(box) {
                if (!box || islandDrag || pieceDrag || dragging) return;
                tipTarget = null;
                islandDragStart = box.start;
                islandDrag = {items: box.items, index: box.index, start: box.start, size: box.size};
            }
            function updateIslandDrag(moved) {
                if (!islandDrag) return;
                const start = Math.max(pieceMargin, Math.min(pieceLength - pieceMargin - islandDrag.size, islandDrag.start + moved));
                const middle = (pieceLength - islandDrag.size) / 2;
                islandDragStart = Math.abs(start - middle) < 10 ? middle : start;
            }
            function endIslandDrag(keep) {
                if (!islandDrag) return;
                if (keep && Math.abs(islandDragStart - islandDrag.start) > 1) saveIslands(islandsNow, islandDrag.items[0]);
                islandDrag = null;
                piecesLanding.restart();
            }
            function pieceStart(id) {
                return pieceDrag?.id === id ? pieceDrag.start + pieceDragOffset : pieceStarts[id] ?? 0;
            }
            // Where an item would start along the dock without its move.
            function naturalStart(item) {
                let start = 0;
                for (let at = item; at && at !== contentItem; at = at.parent) start += vertical ? at.y : at.x;
                return start;
            }
            // Pieces glide while something is dragged and as it lands; a clock that grows a digit just moves over.
            readonly property bool piecesMoving: !!pieceDrag || !!islandDrag || piecesLanding.running
            Timer { id: piecesLanding; interval: 220 }
            function beginPieceDrag(id) {
                if (!spread || pieceDrag || islandDrag || dragging || !(id in pieceStarts)) return;
                tipTarget = null;
                pieceDragOffset = 0;
                pieceDrop = look.slim ? slimRegions : islands;
                pieceDrag = {id, start: pieceStarts[id], size: pieces.find(piece => piece.id === id).size};
            }
            function updatePieceDrag(id, translation) {
                if (pieceDrag?.id !== id) return;
                pieceDragOffset = Math.max(-pieceDrag.start, Math.min(pieceLength - pieceDrag.start - pieceDrag.size, vertical ? translation.y : translation.x));
                const middle = pieceDrag.start + pieceDragOffset + pieceDrag.size / 2;
                const next = look.slim ? SlimLayout.drop(slimRegions, pieces, id, middle, pieceLength, pieceMargin, fit.spacing)
                    : IslandLayout.drop(islands, pieces, islandMetrics, id, middle, 24);
                if (JSON.stringify(next) !== JSON.stringify(pieceDrop)) pieceDrop = next;
            }
            function endPieceDrag(id, keep) {
                if (pieceDrag?.id !== id) return;
                const next = pieceDrop;
                const changed = keep && JSON.stringify(next) !== JSON.stringify(look.slim ? slimRegions : islands);
                piecesLanding.restart();
                if (changed && look.slim) look.set("slimLayout", next);
                else if (changed) saveIslands(next, id);
                pieceDrag = null;
                pieceDrop = null;
            }
            // Where a piece is right now, on its way included.
            component PieceSpot: QtObject {
                id: spot
                required property string piece
                property Item item
                property real at: panel.pieceStart(piece)
                Behavior on at {
                    enabled: look.motion && panel.piecesMoving && panel.pieceDrag?.id !== spot.piece && !panel.islandDrag?.items.includes(spot.piece)
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
            }
            readonly property Component pieceSpot: Component { PieceSpot {} }
            readonly property Component pieceGrab: Component { PieceGrab {} }
            // Drags the piece it is in.
            component PieceGrab: DragHandler {
                required property string piece
                target: null
                enabled: panel.spread && !panel.fullscreen
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.ClosedHandCursor
                xAxis.enabled: !panel.vertical
                yAxis.enabled: panel.vertical
                onActiveTranslationChanged: if (active) panel.updatePieceDrag(piece, activeTranslation)
                onGrabChanged: (transition, point) => {
                    if (transition === PointerDevice.GrabExclusive) panel.beginPieceDrag(piece);
                    else if (transition === PointerDevice.UngrabExclusive) panel.endPieceDrag(piece, true);
                    else if (transition === PointerDevice.CancelGrabExclusive) panel.endPieceDrag(piece, false);
                }
            }
            readonly property var windowsByApp: {
                const groups = new Map();
                for (const client of wins) {
                    const id = root.key(client);
                    if (!groups.has(id)) groups.set(id, []);
                    groups.get(id).push(client);
                }
                return groups;
            }
            function orderedKeys() {
                const visibleKeys = [...new Set([...look.cfg.pins, ...windowsByApp.keys()])];
                const saved = look.cfg.order || [];
                return [...saved.filter(k => visibleKeys.includes(k)), ...visibleKeys.filter(k => !saved.includes(k))];
            }
            readonly property var dockKeys: orderedKeys()
            readonly property var folderItems: look.cfg.stacks ? look.cfg.folders : []
            readonly property var minimizedItems: look.cfg.separateMinimized ? wins.filter(w => w.parked) : []
            property var widgetBudget: ({count: 0, extra: 0, slim: 0})
            // Widgets of Omarchy's bar that an enabled widget stands in for.
            property var coveredBarWidgets: null
            // Omarchy's widgets place their panels as if the dock's window were their bar's, along the whole edge. So it is
            // while there are any, with the dock itself as long as ever in the middle.
            property bool hostsBar: false
            readonly property bool floats: !look.fillEdge && !spread
            readonly property int floatLength: Math.min(vertical ? screen.height : screen.width, (vertical ? tiles.implicitHeight : tiles.implicitWidth) + lengthPadding)
            function refreshWidgetBudget() {
                let count = 0;
                let extra = 0;
                let slim = 0;
                const covers = [];
                let hosts = false;
                for (let i = 0; i < dockWidgets.count; ++i) {
                    const widget = dockWidgets.itemAt(i);
                    if (widget?.dockWidgetReady) {
                        ++count;
                        extra += widget.dockExtraWidth;
                        slim += widget.slimExtra;
                        covers.push(...(widget.item.covers ?? []));
                        hosts = hosts || widget.item.hostsBar === true;
                    }
                }
                if (widgetBudget.count !== count || widgetBudget.extra !== extra || widgetBudget.slim !== slim)
                    widgetBudget = {count, extra, slim};
                hostsBar = hosts;
                if (JSON.stringify(coveredBarWidgets) !== JSON.stringify(covers))
                    coveredBarWidgets = covers;
            }
            // Segments: how far a capsule reaches past its tiles, and what each break between capsules adds to the spacing.
            readonly property int segmentPad: 8
            readonly property int segmentBreak: look.segments ? 2 * segmentPad + 3 : 0
            // Room for the hairline between two widgets, which have no background of their own here.
            readonly property int widgetBreak: look.flatTiles ? 8 : 0
            readonly property int segmentLength: look.segments ? Math.max(0, islandCount - 1) * segmentBreak + (widgetBudget.count + (look.cfg.segmentLayout ? 2 : 0)) * widgetBreak + 14 : 0
            readonly property var fit: DockFit.fit((vertical ? screen.height : screen.width) - lengthPadding - segmentLength - widgetBudget.slim,
                preferredIconSize, look.slim ? Math.min(16, preferredIconSize) : 30,
                look.slim ? Math.max(3, Commons.Style.bar.iconSlot - preferredIconSize) : look.islands ? 8 : 5,
                widgetBudget.count, vertical || look.slim ? 0 : widgetBudget.extra,
                dockKeys.length + recentEntries.length + folderItems.length + minimizedItems.length)
            readonly property var displayedItems: {
                const focused = wins.find(w => !w.parked && w.address === root.state.active);
                const focusedKey = focused ? root.key(focused) : "";
                const priority = [...new Set([...(focusedKey ? [focusedKey] : []), ...look.cfg.pins, ...dockKeys])];
                const allowed = new Set(priority.slice(0, fit.slots));
                const apps = dockKeys.filter(key => allowed.has(key));
                const folderSlots = Math.max(0, fit.slots - apps.length);
                const folders = folderItems.slice(0, folderSlots);
                const minimizedSlots = Math.max(0, folderSlots - folders.length);
                const minimized = minimizedItems.slice(0, minimizedSlots);
                const recent = recentEntries.slice(0, Math.max(0, minimizedSlots - minimized.length));
                return {apps, folders, minimized, recent};
            }
            readonly property var overflowItems: [
                ...dockKeys.filter(key => !displayedItems.apps.includes(key)).map(key => ({kind: "app", key})),
                ...folderItems.slice(displayedItems.folders.length).map(path => ({kind: "folder", path})),
                ...minimizedItems.slice(displayedItems.minimized.length).map(window => ({kind: "window", window})),
                ...recentEntries.slice(displayedItems.recent.length).map(app => ({kind: "recent", app}))
            ]
            function openOverflowItem(entry) {
                switch (entry.kind) {
                case "app": {
                    const windows = wins.filter(w => root.key(w) === entry.key);
                    if (windows.length)
                        requestWindow("cycle", ...windows.map(w => w.address));
                    else
                        root.appFor(entry.key)?.execute();
                    break;
                }
                case "recent":
                    entry.app.execute();
                    break;
                case "window":
                    requestWindow("focus", entry.window.address);
                    break;
                case "folder":
                    stackPath = entry.path;
                    stack.parent = overflowButton;
                    Qt.callLater(() => stack.open());
                    break;
                }
            }
            function reorder(key, destination) {
                const keys = orderedKeys();
                const from = keys.indexOf(key);
                if (from < 0 || destination === from || destination < 0 || destination >= keys.length)
                    return;
                keys.splice(from, 1);
                keys.splice(destination, 0, key);
                // Keep the slots of apps that are currently on other workspaces.
                let next = 0;
                const merged = (look.cfg.order || []).map(k => keys.includes(k) ? keys[next++] : k);
                look.set("order", merged.concat(keys.slice(next)));
            }
            // What letting go now would do to an app's place on the dock, told next to it: pinned among the pinned
            // ones, or unpinned away from the dock.
            property var dragHint: null
            function togglePin(key) {
                const pins = look.cfg.pins;
                look.set("pins", pins.includes(key) ? pins.filter(p => p !== key) : [...pins, key]);
            }
            function pinsHere(key, index) {
                const apps = displayedItems.apps, from = apps.indexOf(key);
                return index !== from && !look.cfg.pins.includes(key) && apps.some((other, i) => other !== key && look.cfg.pins.includes(other) && (i > from ? i - 1 : i) >= index);
            }
            function endDrag() {
                dragHint = null;
                dragging = "";
                dragOffset = 0;
                dropIndex = -1;
            }
            property string selected: ""
            readonly property bool windowMenuVisible: menu.visible
            property var selectedWins: []
            function openMenu(key, button) {
                selected = key;
                selectedWins = key ? wins.filter(c => root.key(c) === key) : [];
                tipTarget = null;
                const center = button.mapToItem(panel.contentItem, button.width / 2, button.height / 2);
                menuHost.anchorPoint = center;
                menuHost.visible = true;
                menu.open();
            }
            function toggleMenuWindow(window) {
                panel.requestWindow(window.parked ? "focus" : "minimize", window.address);
                menu.close();
            }
            property Item tipTarget: null
            function tip(item, show) {
                if (show) {
                    tipExit.stop();
                    tipTarget = item;
                    tipDelay.restart();
                } else if (tipTarget === item) {
                    tipExit.restart();
                }
            }
            Timer {
                id: tipExit
                interval: 320
                onTriggered: {
                    if (!previewHover.hovered && !panel.tipTarget?.hovered && !hover.hovered)
                        panel.tipTarget = null;
                }
            }
            Timer {
                id: tipDelay
                interval: 450
            }
            PanelWindow {
                id: hint
                visible: !!panel.dragHint && panel.shown || !panel.dragging && !panel.widgetDrag && !panel.piecesMoving && !!panel.tipTarget && (panel.tipTarget.hovered || panel.previewWindows.length > 0) && !tipDelay.running && !menu.opened && !overflowMenu.opened && panel.shown
                color: "transparent"
                mask: Region {
                    item: hint.previews.length ? hintBody : null
                }
                readonly property var previews: visible ? panel.previewWindows : []
                readonly property int availableWidth: Math.max(150, panel.screen.width - (panel.vertical ? panel.extent : 0) - 16)
                readonly property int columns: Math.max(1, Math.min(4, previews.length, Math.floor((availableWidth - 18) / 208)))
                readonly property int cardWidth: Math.min(286, Math.floor((availableWidth - 18 - (columns - 1) * 8) / columns))
                readonly property int thumbnailHeight: Math.max(90, Math.min(166, Math.round(cardWidth * 0.60), panel.screen.height - 124))
                readonly property bool scrollable: previews.length > columns
                readonly property color muted: Qt.alpha(look.ink, 0.7)
                readonly property color shelf: Qt.tint(look.background, Qt.alpha(look.ink, 0.045))
                implicitWidth: previews.length ? columns * cardWidth + (columns - 1) * 8 + 18 : Math.min(280, label.implicitWidth + 20)
                implicitHeight: previews.length ? thumbnailHeight + 82 + (scrollable ? 10 : 0) : 28
                Connections {
                    target: panel
                    function onTipTargetChanged() { previewList.positionViewAtBeginning(); }
                }
                screen: panel.screen
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "orla-preview"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                readonly property point center: panel.dragHint ? panel.dragHint.at : panel.tipTarget && !panel.piecesMoving ? panel.tipTarget.mapToItem(panel.contentItem, panel.tipTarget.width / 2, panel.tipTarget.height / 2) : Qt.point(0, 0)
                anchors.left: !panel.vertical || look.cfg.position === "left"
                anchors.right: panel.vertical && look.cfg.position === "right"
                anchors.bottom: !panel.vertical && !panel.top
                anchors.top: panel.vertical || panel.top
                margins.bottom: panel.vertical || panel.top ? 0 : panel.reach - 4
                margins.left: panel.vertical ? panel.extent - 4 : Math.max(0, Math.min(screen.width - width, (screen.width - panel.width) / 2 + center.x - width / 2))
                margins.right: panel.vertical ? panel.extent - 4 : 0
                margins.top: panel.vertical ? Math.max(0, Math.min(screen.height - height, (screen.height - panel.height) / 2 + center.y - height / 2)) : panel.top ? panel.reach - 4 : 0
                Rectangle {
                    id: hintBody
                    HoverHandler {
                        id: previewHover
                        enabled: hint.previews.length > 0
                        onHoveredChanged: {
                            if (hovered)
                                tipExit.stop();
                            else
                                tipExit.restart();
                        }
                    }
                    anchors.fill: parent
                    radius: hint.previews.length ? 14 : 9
                    color: hint.previews.length ? hint.shelf : look.surface
                    border.color: look.outline
                    Text {
                        id: label
                        visible: !hint.previews.length
                        anchors.fill: parent
                        anchors.margins: 2
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: look.ink
                        text: panel.dragHint?.text ?? (panel.tipTarget?.Accessible.name || "")
                    }
                    ColumnLayout {
                        visible: hint.previews.length > 0
                        anchors.fill: parent
                        anchors.margins: 9
                        spacing: 7
                        RowLayout {
                            spacing: 7
                            Image {
                                Layout.preferredWidth: 19
                                Layout.preferredHeight: 19
                                sourceSize: Qt.size(38, 38)
                                source: hint.previews.length ? Quickshell.iconPath(root.entry(hint.previews[0])?.icon || "application-x-executable", true) : ""
                            }
                            Text {
                                Layout.fillWidth: true
                                text: label.text
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: look.ink
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                            }
                            Text {
                                visible: hint.previews.length > 1
                                text: Tr.n(hint.previews.length, "1 window", "%1 windows")
                                color: hint.muted
                                font.pixelSize: 11
                            }
                        }
                        ListView {
                            id: previewList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            orientation: ListView.Horizontal
                            clip: true
                            spacing: 8
                            cacheBuffer: 0
                            boundsBehavior: Flickable.StopAtBounds
                            interactive: hint.scrollable
                            model: hint.previews
                            ScrollBar.horizontal: ScrollBar {
                                policy: hint.scrollable ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                            }
                            WheelHandler {
                                enabled: hint.scrollable
                                rotationScale: 1
                                target: null
                                onWheel: event => {
                                    const delta = event.pixelDelta.x || event.pixelDelta.y ||
                                        (event.angleDelta.x || event.angleDelta.y) / 120 * (hint.cardWidth + previewList.spacing);
                                    previewList.contentX = Math.max(0, Math.min(previewList.contentWidth - previewList.width, previewList.contentX - delta));
                                    event.accepted = true;
                                }
                            }
                            delegate: Rectangle {
                                id: card
                                required property var modelData
                                readonly property bool focused: !modelData.parked && modelData.address === root.state.active
                                width: hint.cardWidth
                                height: hint.thumbnailHeight + 36
                                radius: 10
                                color: Qt.tint(hint.shelf, Qt.alpha(focused ? look.focusAccent : look.ink, cardHover.hovered ? 0.13 : 0.07))
                                border.color: focused || cardHover.hovered ? look.focusAccent : Qt.alpha(look.ink, 0.13)
                                border.width: focused ? 2 : 1
                                HoverHandler { id: cardHover }
                                RowLayout {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.leftMargin: 9
                                    anchors.rightMargin: 6
                                    height: 30
                                    spacing: 4
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        text: card.modelData.title || label.text
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        color: look.ink
                                        font.pixelSize: 12
                                        font.weight: card.focused ? Font.DemiBold : Font.Medium
                                        verticalAlignment: Text.AlignVCenter
                                        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                        TapHandler {
                                            onTapped: {
                                                panel.requestWindow("focus", card.modelData.address);
                                                panel.tipTarget = null;
                                            }
                                        }
                                    }
                                    ToolButton {
                                        id: previewWindowAction
                                        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                        text: card.modelData.parked ? Tr.t("Restore") : Tr.t("Minimize")
                                        Accessible.name: text + " " + (card.modelData.title || label.text)
                                        padding: 4
                                        leftPadding: 7
                                        rightPadding: 7
                                        contentItem: Text {
                                            text: previewWindowAction.text
                                            color: look.ink
                                            font.pixelSize: card.modelData.parked ? 11 : 10
                                            font.weight: card.modelData.parked ? Font.DemiBold : Font.Normal
                                        }
                                        background: Rectangle {
                                            radius: 6
                                            // What a minimized window is waiting for.
                                            color: card.modelData.parked ? Qt.alpha(look.focusAccent, previewWindowAction.hovered ? 0.5 : 0.3)
                                                : Qt.alpha(look.ink, previewWindowAction.hovered ? 0.16 : 0.07)
                                        }
                                        onClicked: {
                                            panel.requestWindow(card.modelData.parked ? "focus" : "minimize", card.modelData.address);
                                            panel.tipTarget = null;
                                        }
                                    }
                                }
                                WindowThumb {
                                    x: 6
                                    y: 30
                                    width: card.width - 12
                                    height: hint.thumbnailHeight
                                    radius: 6
                                    client: card.modelData
                                    opacity: card.modelData.parked && !cardHover.hovered ? 0.62 : 1
                                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: {
                                            panel.requestWindow("focus", card.modelData.address);
                                            panel.tipTarget = null;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // With islands anywhere along the edge, the window spans it; the mask below lets the pointer through between them.
            readonly property bool wholeEdge: look.fillEdge || spread || hostsBar
            anchors.bottom: vertical ? wholeEdge : !top
            anchors.top: vertical ? wholeEdge : top
            anchors.left: vertical ? look.cfg.position === "left" : wholeEdge
            anchors.right: vertical ? look.cfg.position === "right" : wholeEdge
            readonly property int extent: look.slim ? barExtent : panel.iconSize + (look.omarchyLayout ? 16 : 22) + look.dockExtraThickness
            readonly property int lengthPadding: look.shelfLayout ? 44 : 28
            property real reveal: shown ? 1 : 0
            Behavior on reveal {
                enabled: look.motion && look.cfg.auto && !panel.fullscreen
                NumberAnimation {
                    duration: 170
                    easing.type: Easing.OutCubic
                }
            }
            readonly property bool expanded: shown || reveal > 0
            implicitWidth: vertical ? (expanded ? extent : 3) : wholeEdge ? screen.width : Math.min(screen.width, tiles.implicitWidth + lengthPadding)
            implicitHeight: !vertical ? (expanded ? extent : 3) : wholeEdge ? screen.height : Math.min(screen.height, tiles.implicitHeight + lengthPadding)
            exclusiveZone: look.cfg.auto ? 0 : extent
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"
            WlrLayershell.namespace: "orla-dock"
            // Let clicks outside the notch or the islands reach the windows underneath.
            Instantiator {
                id: islandRegions
                model: look.segments ? panel.islandPlan.boxes.length : 0
                property var regions: []
                onObjectAdded: regions = Array.from({length: count}, (_, index) => objectAt(index)).filter(Boolean)
                onObjectRemoved: regions = Array.from({length: count}, (_, index) => objectAt(index)).filter(Boolean)
                Region {
                    required property int index
                    readonly property var box: panel.islandPlan.boxes[index] ?? {start: 0, size: 0}
                    x: panel.vertical ? 0 : box.start
                    y: panel.vertical ? box.start : 0
                    width: panel.vertical ? panel.width : box.size
                    height: panel.vertical ? box.size : panel.height
                }
            }
            Region { id: islandMask; regions: islandRegions.regions }
            mask: look.segments && expanded ? islandMask : dockMask
            Region {
                id: dockMask
                readonly property bool fitted: look.notch || panel.hostsBar && panel.floats
                width: fitted && !panel.vertical ? Math.min(panel.width, panel.floatLength) : panel.width
                height: fitted && panel.vertical ? Math.min(panel.height, panel.floatLength) : panel.height
                x: Math.round((panel.width - width) / 2)
                y: Math.round((panel.height - height) / 2)
            }
            // Glass blur comes from Hyprland's layer rule for orla-* surfaces (see `orla plugin-start`): it blurs wherever
            // the dock draws, which also holds on rotated monitors, where an app-requested blur region lands misplaced.
            HoverHandler {
                id: hover
                onHoveredChanged: if (!hovered) {
                    linger.restart();
                    tipExit.restart();
                }
            }
            Timer { id: fileDragGrace; interval: 800 }
            DropArea {
                anchors.fill: parent
                keys: ["text/uri-list"]
                // Apps dragged in from a file manager stay on the dock.
                property var incoming: []
                function finish() {
                    if (incoming.length) panel.dragHint = null;
                    incoming = [];
                }
                onEntered: event => {
                    fileDragGrace.restart();
                    const ids = Array.from(event.urls || [], url => decodeURIComponent(url.toString()).match(/([^/]+)\.desktop$/)?.[1] ?? "");
                    incoming = [...new Set(ids)].filter(id => id && root.appsById.has(id) && !look.cfg.pins.includes(id));
                    if (incoming.length) panel.dragHint = {text: Tr.t("Pin to the dock"), at: Qt.point(panel.width / 2, panel.height / 2)};
                    event.accept(Qt.CopyAction);
                }
                onPositionChanged: fileDragGrace.restart()
                onExited: finish()
                onDropped: event => {
                    event.accepted = incoming.length > 0;
                    if (incoming.length) look.set("pins", [...look.cfg.pins, ...incoming]);
                    finish();
                }
            }
            Timer {
                id: linger
                interval: 450
            }
            Item {
                id: shelf
                anchors.fill: parent
                anchors.margins: look.omarchyLayout || look.notch ? 0 : 3
                readonly property real around: panel.hostsBar && panel.floats ? Math.round(((panel.vertical ? panel.height : panel.width) - panel.floatLength) / 2) : 0
                anchors.leftMargin: look.fillEdge && !panel.vertical ? 0 : anchors.margins + (panel.vertical ? 0 : around)
                anchors.rightMargin: anchors.leftMargin
                anchors.topMargin: look.fillEdge && panel.vertical ? 0 : anchors.margins + (panel.vertical ? around : 0)
                anchors.bottomMargin: anchors.topMargin
                readonly property color barStart: look.glassFinish ? Qt.alpha(look.glassTop, look.glassFill) : Qt.alpha(Qt.tint(look.background, Qt.alpha(look.ink, 0.09)), look.cfg.glass ? 0.84 : 1)
                readonly property color barEnd: look.glassFinish ? Qt.alpha(look.glassBottom, look.glassFill) : Qt.alpha(look.background, look.cfg.glass ? 0.78 : 1)
                readonly property color neonStart: Qt.tint(look.dockBase, Qt.alpha(look.dockAccent, panel.top || look.cfg.position === "left" ? 0.16 : 0.08))
                readonly property color neonEnd: Qt.tint(look.dockBase, Qt.alpha(look.dockAccent, panel.top || look.cfg.position === "left" ? 0.08 : 0.16))
                                visible: panel.reveal > 0
                opacity: panel.reveal
                transform: Translate {
                    x: panel.vertical ? (look.cfg.position === "left" ? -1 : 1) * panel.extent * (1 - panel.reveal) : 0
                    y: panel.vertical ? 0 : (panel.top ? -1 : 1) * panel.extent * (1 - panel.reveal)
                }
                Rectangle {
                    anchors.fill: parent
                    visible: look.omarchyLayout
                    color: Commons.Color.bar.background
                }
                // The dock's surface in its finish: one for the whole bar, or one behind each segment.
                Component {
                    id: barSurface
                    Item {
                        id: bar
                        readonly property real radius: Math.min(look.previewDockRounding, width / 2, height / 2)
                        Repeater {
                            model: look.neon ? [0.07, 0.12, 0.23] : []
                            delegate: Rectangle {
                                required property int index
                                required property real modelData
                                anchors.fill: bar
                                anchors.margins: index * 2 - 2
                                radius: bar.radius > 0 ? Math.max(0, bar.radius - anchors.margins) : 0
                                color: "transparent"
                                border.width: 2
                                border.color: Qt.alpha(look.dockAccent, modelData)
                            }
                        }
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: look.neon ? 3 : 0
                            radius: bar.radius > 0 ? Math.max(0, bar.radius - anchors.margins) : 0
                            color: look.dockBase
                            gradient: look.paper ? null : look.neon ? neonGradient : shelfGradient
                            border.color: look.neon ? Qt.tint(look.dockAccent, Qt.alpha("white", 0.36)) :
                                look.dockDepth ? Qt.alpha(look.ink, 0.16) :
                                look.paper ? Qt.alpha(look.ink, 0.20) : look.glassFinish ? look.glassOutline : look.outline
                            Gradient {
                                id: neonGradient
                                orientation: panel.vertical ? Gradient.Horizontal : Gradient.Vertical
                                GradientStop { position: 0; color: shelf.neonStart }
                                GradientStop { position: 0.5; color: look.dockBase }
                                GradientStop { position: 1; color: shelf.neonEnd }
                            }
                            Gradient {
                                id: shelfGradient
                                orientation: look.glassFinish && panel.vertical ? Gradient.Horizontal : Gradient.Vertical
                                GradientStop {
                                    position: 0; color: shelf.barStart
                                }
                                GradientStop {
                                    position: 1; color: shelf.barEnd
                                }
                            }
                            Rectangle {
                                visible: !look.paper && !look.neon && !look.dockDepth
                                anchors.fill: parent
                                anchors.margins: 1
                                radius: Math.max(0, parent.radius - 1)
                                color: "transparent"
                                border.color: look.glassFinish ? "#30ffffff" : "#25ffffff"
                            }
                            DockSide {
                                visible: look.dockDepth
                                vertical: panel.vertical
                                leftEdge: look.cfg.position === "left"
                                topEdge: panel.top
                                radius: parent.radius
                                color: Qt.darker(look.dockBase, 1.45)
                            }
                        }
                    }
                }
                Loader {
                    anchors.fill: parent
                    active: look.dockLayout === "bar"
                    sourceComponent: barSurface
                }
                Loader {
                    active: look.shelfLayout
                    anchors.fill: parent
                    sourceComponent: DockShelf {
                        vertical: panel.vertical
                        leftEdge: look.cfg.position === "left"
                        topEdge: panel.top
                        depth: 21 + look.dockExtraThickness
                        raisedEdge: look.dockDepth
                        rounding: look.previewDockRounding
                        neon: look.neon
                        rearColor: look.glassFinish ? Qt.alpha(look.glassTop, look.glassFill) : Qt.tint(look.dockBase,
                            Qt.alpha(look.neon ? look.dockAccent : look.dockInk, look.paper ? 0.015 : look.neon ? 0.22 : 0.13))
                        frontColor: look.glassFinish ? Qt.alpha(look.glassBottom, look.glassFill) : look.dockBase
                        faceColor: look.glassFinish ? Qt.alpha(look.glassFace, look.glassFill) : Qt.darker(look.dockBase, 1.22)
                        edgeColor: look.glassFinish ? look.glassOutline :
                            look.neon ? look.dockAccent : Qt.alpha(look.dockInk, look.paper ? 0.22 : 0.44)
                    }
                }
                Loader {
                    anchors.fill: parent
                    active: look.notch
                    sourceComponent: DockNotch {
                        horizontal: panel.vertical && (look.glassFinish || look.neon)
                        colors: look.paper ? [look.dockBase, look.dockBase]
                            : look.neon ? [shelf.neonStart, look.dockBase, shelf.neonEnd]
                            : [shelf.barStart, shelf.barEnd]
                        vertical: panel.vertical
                        leftEdge: look.cfg.position === "left"
                        topEdge: panel.top
                        contentLength: (vertical ? tiles.implicitHeight : tiles.implicitWidth) + 12
                    }
                }
                Repeater {
                    id: islandFaces
                    // By their first piece, so an island keeps its face while it moves past others.
                    model: ScriptModel {
                        objectProp: "key"
                        values: look.segments ? panel.islandPlan.boxes.map(box => ({key: box.items[0]})) : []
                    }
                    Item {
                        id: island
                        required property var modelData
                        readonly property var box: panel.islandPlan.boxes.find(box => box.items.includes(modelData.key)) ?? null
                        readonly property bool held: !!panel.islandDrag?.items.includes(modelData.key)
                        property real start: box?.start ?? 0
                        property real size: box?.size ?? 0
                        Behavior on start {
                            enabled: look.motion && panel.piecesMoving && !island.held
                            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                        }
                        Behavior on size {
                            enabled: look.motion && panel.piecesMoving
                            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                        }
                        x: panel.vertical ? 0 : start - shelf.x
                        y: panel.vertical ? start - shelf.y : 0
                        width: panel.vertical ? shelf.width : size
                        height: panel.vertical ? size : shelf.height
                        Loader {
                            anchors.fill: parent
                            sourceComponent: barSurface
                        }
                        // The rim around the tiles moves the island. A plain MouseArea, since it only gets the presses that
                        // nothing above wants; a drag handler would compete with the pieces' own.
                        MouseArea {
                            id: rim
                            property real from: 0
                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: true
                            enabled: !panel.fullscreen
                            // Not there at all where a piece is, so its cursor and its grip do not show over one either.
                            containmentMask: QtObject {
                                function contains(point: point): bool {
                                    const across = panel.vertical ? point.x - rim.width / 2 : point.y - rim.height / 2;
                                    const at = (panel.vertical ? point.y : point.x) + island.start;
                                    return point.x >= 0 && point.y >= 0 && point.x < rim.width && point.y < rim.height
                                        && (Math.abs(across) > panel.iconSize / 2 || !panel.pieces.some(piece => {
                                            const start = panel.pieceStarts[piece.id];
                                            return piece.size > 0 && at >= start && at <= start + piece.size;
                                        }));
                                }
                            }
                            cursorShape: island.held ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            function along(mouse) {
                                const at = mapToItem(panel.contentItem, mouse.x, mouse.y);
                                return panel.vertical ? at.y : at.x;
                            }
                            onPressed: mouse => from = along(mouse)
                            onPositionChanged: mouse => {
                                if (!pressed) return;
                                const moved = along(mouse) - from;
                                if (!island.held && Math.abs(moved) > 6) panel.beginIslandDrag(island.box);
                                if (island.held) panel.updateIslandDrag(moved);
                            }
                            onReleased: panel.endIslandDrag(true)
                            onCanceled: panel.endIslandDrag(false)
                        }
                        // A grip on the edge away from the screen's, as on the file tray.
                        Rectangle {
                            readonly property bool far: look.cfg.position === "left" || panel.top
                            opacity: island.held || root.arranging ? 0.75 : rim.containsMouse ? 0.4 : 0
                            Behavior on opacity { NumberAnimation { duration: 140 } }
                            width: panel.vertical ? 2 : 22
                            height: panel.vertical ? 22 : 2
                            radius: 1
                            color: look.dockInk
                            x: panel.vertical ? (far ? parent.width - 5 : 3) : (parent.width - width) / 2
                            y: panel.vertical ? (parent.height - height) / 2 : far ? parent.height - 5 : 3
                        }
                    }
                }
                Repeater {
                    // Pieces side by side on one island are told apart by a hairline.
                    model: ScriptModel {
                        objectProp: "before"
                        values: look.flatTiles ? panel.islandPlan.seams : []
                    }
                    Rectangle {
                        id: seam
                        required property var modelData
                        property real at: Math.floor(panel.islandPlan.seams.find(each => each.before === modelData.before)?.at ?? 0)
                        Behavior on at {
                            enabled: look.motion && panel.piecesMoving && !panel.islandDrag?.items.includes(seam.modelData.before)
                            NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                        }
                        x: panel.vertical ? (parent.width - width) / 2 : at - shelf.x
                        y: panel.vertical ? at - shelf.y : (parent.height - height) / 2
                        width: panel.vertical ? panel.iconSize * 0.5 : 1
                        height: panel.vertical ? 1 : panel.iconSize * 0.5
                        color: Qt.alpha(look.dockInk, 0.22)
                    }
                }
                Grid {
                    id: tiles
                    // Spread out, the pieces stand anywhere on the dock, and Qt does not look for what is under the pointer
                    // outside the bounds of a group: so the groups span the dock then.
                    readonly property real across: Math.round(((panel.vertical ? parent.width : parent.height) - panel.iconSize) / 2)
                    anchors.centerIn: panel.spread ? undefined : parent
                    x: panel.spread && panel.vertical ? across : 0
                    y: panel.spread && !panel.vertical ? across : 0
                    width: panel.spread && !panel.vertical ? parent.width : implicitWidth
                    height: panel.spread && panel.vertical ? parent.height : implicitHeight
                    anchors.verticalCenterOffset: look.shelfLayout && !panel.vertical ? (panel.top ? 3 : -3) : 0
                    anchors.horizontalCenterOffset: look.shelfLayout && panel.vertical ? (look.cfg.position === "left" ? 3 : -3) : 0
                    columns: panel.vertical ? 1 : children.length + 1
                    spacing: panel.fit.spacing + panel.segmentBreak
                    Item {
                        id: appGroup
                        width: appTiles.implicitWidth
                        height: appTiles.implicitHeight
                        PieceSpot { id: appGroupSpot; piece: "apps"; item: appGroup }
                        readonly property real pieceShift: panel.spread ? appGroupSpot.at - panel.naturalStart(appGroup) : 0
                        transform: Translate {
                            x: panel.vertical ? 0 : appGroup.pieceShift
                            y: panel.vertical ? appGroup.pieceShift : 0
                        }
                        Grid {
                            id: appTiles
                            // One line, sized to its items: spare columns would add a trailing gap.
                            rows: panel.vertical ? -1 : 1
                            columns: panel.vertical ? 1 : -1
                            spacing: panel.fit.spacing
                            ToolButton {
                                id: appsButton
                                HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                width: panel.iconSize
                                height: width
                                padding: 0
                                hoverEnabled: true
                                Accessible.name: Tr.t("Applications")
                                PieceGrab { piece: "apps" }
                                onHoveredChanged: panel.tip(this, hovered)
                                onClicked: {
                                    panel.tipTarget = null;
                                    Quickshell.execDetached(["omarchy", "menu", "summon", "apps"]);
                                }
                                background: Rectangle {
                                    radius: look.omarchyLayout ? 0 : Math.round(appsButton.width * 0.23)
                                    color: Qt.alpha(look.dockInk, appsButton.down ? 0.18 : appsButton.hovered ? 0.12 : look.omarchyLayout || look.flatTiles ? 0 : 0.06)
                                    border.color: appsButton.visualFocus ? look.dockAccent : look.omarchyLayout || look.flatTiles ? "transparent" : Qt.alpha(look.dockInk, 0.14)
                                }
                                contentItem: Item {
                                    TileRelief {
                                        anchors.fill: parent
                                        visible: !look.slim && look.cfg.tileFill === "raised"
                                        surface: look.background
                                        ink: look.ink
                                    }
                                    OmarchyLauncher { visible: look.omarchyLayout }
                                    Grid {
                                        visible: !look.omarchyLayout
                                        anchors.centerIn: parent
                                        columns: 3
                                        spacing: Math.max(2, Math.round(appsButton.width * 0.065))
                                        Repeater {
                                            model: 9
                                            Rectangle {
                                                width: Math.max(3, Math.round(appsButton.width * 0.11))
                                                height: width
                                                radius: width / 3
                                                color: look.dockInk
                                            }
                                        }
                                    }
                                }
                            }
                            Item {
                                visible: look.segments
                                width: panel.vertical ? panel.iconSize : 9
                                height: panel.vertical ? 9 : panel.iconSize
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: panel.vertical ? parent.width * 0.5 : 1
                                    height: panel.vertical ? 1 : parent.height * 0.5
                                    color: Qt.alpha(look.dockInk, 0.28)
                                }
                            }
                            Repeater {
                                property string keyList: JSON.stringify(panel.displayedItems.apps)
                                model: JSON.parse(keyList)
                                ToolButton {
                                    id: tile
                                    required property string modelData
                                    required property int index
                                    readonly property int sourceIndex: panel.dragging ? panel.displayedItems.apps.indexOf(panel.dragging) : -1
                                    readonly property real shift: !panel.dragging ? 0 : panel.dragging === modelData ? panel.dragOffset : index > sourceIndex && index <= panel.dropIndex ? -(width + appTiles.spacing) : index < sourceIndex && index >= panel.dropIndex ? width + appTiles.spacing : 0
                                    property var app: root.appFor(tile.modelData)
                                    property var windows: panel.windowsByApp.get(modelData) || []
                                    readonly property int minimizedCount: windows.filter(w => w.parked).length
                                    readonly property bool resting: look.cfg.indicators !== false && minimizedCount > 0 && minimizedCount === windows.length
                                    width: panel.iconSize
                                    height: width
                                    readonly property bool hasFocusedWindow: windows.some(w => !w.parked && w.address === root.state.active)
                                    background: Rectangle {
                                        radius: Math.round(tile.width * 0.25)
                                        color: Qt.alpha(look.focusAccent, look.light ? 0.20 : 0.32)
                                        border.color: Qt.alpha(look.light ? Qt.darker(look.focusAccent, 1.25) : Qt.lighter(look.focusAccent, 1.4), 0.9)
                                        border.width: 1
                                        opacity: tile.hasFocusedWindow && !look.omarchyLayout ? 1 : 0
                                        Behavior on opacity {
                                            enabled: look.motion
                                            NumberAnimation { duration: 110 }
                                        }
                                        transform: Translate {
                                            x: panel.vertical ? 0 : tile.shift
                                            y: panel.vertical ? tile.shift : 0
                                        }
                                    }
                                    hoverEnabled: true
                                    opacity: panel.dragging === modelData && panel.dragHint?.leaves ? 0.45 : 1
                                    z: panel.dragging === modelData ? 2 : hovered ? 1 : 0
                                    padding: 0
                                    contentItem: DockGlyph {
                                        raised: !look.slim && look.cfg.tileFill === "raised"
                                        surface: look.background
                                        ink: look.ink
                                        transform: Translate {
                                            x: panel.vertical ? 0 : tile.shift
                                            y: panel.vertical ? tile.shift : 0
                                        }
                                        button: tile
                                        resting: tile.resting
                                        source: Quickshell.iconPath(tile.app?.icon || tile.modelData, true)
                                        edge: look.cfg.position
                                        zoomEnabled: !look.slim && look.cfg.zoom
                                        motion: look.motion
                                    }
                                    Rectangle {
                                        visible: tile.windows.length > 1
                                        z: 5
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.topMargin: -2
                                        anchors.rightMargin: -1
                                        transform: Translate {
                                            x: panel.vertical ? 0 : tile.shift
                                            y: panel.vertical ? tile.shift : 0
                                        }
                                        height: 18
                                        width: Math.max(height, countLabel.implicitWidth + 8)
                                        radius: height / 2
                                        color: "#364760"
                                        border.color: "#b6c5da"
                                        Text {
                                            id: countLabel
                                            anchors.centerIn: parent
                                            color: "white"
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            text: tile.windows.length
                                        }
                                    }
                                    readonly property int unread: root.unread[modelData] ?? 0
                                    Rectangle {
                                        visible: tile.unread > 0
                                        z: 5
                                        x: -1
                                        y: look.slim ? 0 : -2
                                        transform: Translate {
                                            x: panel.vertical ? 0 : tile.shift
                                            y: panel.vertical ? tile.shift : 0
                                        }
                                        height: look.slim ? 7 : 18
                                        width: look.slim ? height : Math.max(height, unreadLabel.implicitWidth + 9)
                                        radius: height / 2
                                        color: look.dockAccent
                                        border.color: Qt.alpha(look.dockBase, 0.75)
                                        Text {
                                            id: unreadLabel
                                            visible: !look.slim
                                            anchors.centerIn: parent
                                            color: look.dockAccent.hslLightness > 0.55 ? "#16181f" : "white"
                                            font.pixelSize: 11
                                            font.weight: Font.Bold
                                            text: tile.unread > 99 ? "99+" : tile.unread
                                        }
                                    }
                                    // Goes through the app's windows, leaving the minimized ones where they are.
                                    WheelHandler {
                                        property real turned: 0
                                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                        target: null
                                        onWheel: event => {
                                            turned += event.angleDelta.y || event.angleDelta.x;
                                            if (Math.abs(turned) < 120) return;
                                            const step = turned > 0 ? -1 : 1;
                                            turned = 0;
                                            const open = tile.windows.filter(w => !w.parked);
                                            if (!open.length) return;
                                            const now = open.findIndex(w => w.address === root.state.active);
                                            const next = open[now < 0 ? 0 : (now + step + open.length) % open.length];
                                            if (next.address !== root.state.active) panel.requestWindow("focus", next.address);
                                        }
                                    }
                                    FileDrop {
                                        anchors.fill: parent; z: 4
                                        helper: root.helper; light: look.light; appId: tile.app?.id || ""
                                        onContainsDragChanged: { panel.fileHoverCount += containsDrag ? 1 : -1; fileDragGrace.restart() }
                                        onLaunchRequested: if (look.launchMotion) tile.contentItem.bounce()
                                        onCompatibleChanged: if (compatible) panel.tipTarget = null
                                    }
                                    Accessible.name: (app?.name || modelData) + (minimizedCount > 0
                                        ? " · " + Tr.n(minimizedCount, "1 minimized window", "%1 minimized windows") : "")
                                        + (unread > 0 ? " · " + Tr.n(unread, "1 notification", "%1 notifications") : "")
                                    onHoveredChanged: panel.tip(tile, hovered)
                                    TapHandler {
                                        acceptedButtons: Qt.MiddleButton
                                        onTapped: { if (look.launchMotion && tile.app) tile.contentItem.bounce(); root.newWindow(tile.app) }
                                    }
                                    function activateApp() {
                                        if (!windows.length) {
                                            if (app && look.launchMotion)
                                                contentItem.bounce();
                                            app?.execute();
                                            return;
                                        }
                                        panel.requestWindow("cycle", ...windows.map(w => w.address));
                                    }
                                    onClicked: activateApp()
                                    MouseArea {
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton
                                        preventStealing: true
                                        property real start: 0
                                        property bool moved: false
                                        // Far enough from the dock to leave it.
                                        property bool away: false
                                        cursorShape: panel.dragging === tile.modelData ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                        onPressed: mouse => {
                                            start = panel.vertical ? mouse.y : mouse.x;
                                            moved = false;
                                        }
                                        onPositionChanged: mouse => {
                                            if (!pressed)
                                                return;
                                            const delta = (panel.vertical ? mouse.y : mouse.x) - start;
                                            const left = look.cfg.position === "left";
                                            away = (panel.vertical ? (left ? mouse.x - width : -mouse.x) : panel.top ? mouse.y - height : -mouse.y) > tile.width;
                                            if (!moved && !away && Math.abs(delta) < Qt.styleHints.startDragDistance)
                                                return;
                                            moved = true;
                                            panel.tipTarget = null;
                                            panel.dragging = tile.modelData;
                                            const step = tile.width + appTiles.spacing;
                                            const last = panel.displayedItems.apps.length - 1;
                                            panel.dragOffset = Math.max(-tile.index * step, Math.min((last - tile.index) * step, delta));
                                            panel.dropIndex = tile.index + Math.round(panel.dragOffset / step);
                                            const pinned = look.cfg.pins.includes(tile.modelData);
                                            const text = away ? (pinned ? Tr.t("Unpin") : "") : panel.pinsHere(tile.modelData, panel.dropIndex) ? Tr.t("Pin") : "";
                                            const at = tile.mapToItem(panel.contentItem, tile.width / 2, tile.height / 2);
                                            if (panel.vertical) at.y += panel.dragOffset; else at.x += panel.dragOffset;
                                            panel.dragHint = text ? {text, at, leaves: away} : null;
                                        }
                                        onReleased: mouse => {
                                            if (!moved) {
                                                if (contains(Qt.point(mouse.x, mouse.y)))
                                                    tile.activateApp();
                                                return;
                                            }
                                            const pt = mapToItem(panel.contentItem, mouse.x, mouse.y);
                                            const key = tile.modelData;
                                            const pin = away ? look.cfg.pins.includes(key) : panel.pinsHere(key, panel.dropIndex);
                                            const destination = !away && panel.contentItem.contains(pt) ? panel.dockKeys.indexOf(panel.displayedItems.apps[panel.dropIndex]) : -1;
                                            moved = false;
                                            panel.endDrag();
                                            // Last: the new order rebuilds the tiles, this one included.
                                            const dock = panel;
                                            if (pin) dock.togglePin(key);
                                            dock.reorder(key, destination);
                                        }
                                        onCanceled: if (moved)
                                            panel.endDrag()
                                        Component.onDestruction: if (moved && panel && panel.dragging === tile.modelData)
                                            panel.endDrag()
                                    }
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: {
                                            panel.openMenu(tile.modelData, tile);
                                        }
                                    }
                                    WindowMarks {
                                        anchors.bottom: parent.bottom
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        visible: !look.omarchyLayout && look.cfg.indicators !== false && tile.windows.length > 0
                                        open: tile.windows.length > tile.minimizedCount
                                        minimized: tile.minimizedCount > 0
                                        length: look.islands || look.segments ? Math.round(tile.width * 0.27) : 4
                                        ink: look.dockInk
                                        transform: Translate {
                                            x: panel.vertical ? 0 : tile.shift
                                            y: panel.vertical ? tile.shift : 0
                                        }
                                    }
                                    OmarchyIndicator {
                                        position: look.cfg.position
                                        focused: tile.hasFocusedWindow
                                        slim: look.slim
                                        indicatorStyle: look.cfg.slimIndicatorStyle || "line"
                                        visible: look.omarchyLayout && (focused || (look.cfg.indicators !== false && tile.windows.length > 0))
                                        resting: tile.resting
                                        transform: Translate {
                                            x: panel.vertical ? 0 : tile.shift
                                            y: panel.vertical ? tile.shift : 0
                                        }
                                    }
                                }
                            }
                            Item {
                                // With nothing after it, a segment has no use for the divider: only the resize handle stays.
                                readonly property bool last: look.segments && !panel.displayedItems.recent.length && !panel.displayedItems.folders.length && !panel.displayedItems.minimized.length
                                readonly property int breadth: last ? 6 : 12
                                width: panel.vertical ? panel.iconSize : breadth
                                height: panel.vertical ? breadth : panel.iconSize
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: panel.vertical ? parent.width * 0.66 : 2
                                    height: panel.vertical ? 2 : parent.height * 0.66
                                    radius: 1
                                    visible: !look.islands && !parent.last || grip.containsMouse || grip.pressed
                                    color: look.omarchyLayout ? Qt.alpha(look.dockInk, grip.containsMouse ? 1 : 0.32) : grip.containsMouse ? "#e1e3ef" : "#80838f"
                                }
                                MouseArea {
                                    id: grip
                                    enabled: !look.slim
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    preventStealing: true
                                    cursorShape: panel.vertical ? Qt.SizeHorCursor : Qt.SizeVerCursor
                                    property real start: 0
                                    property int initial: 0
                                    function coordinate(m) {
                                        const pt = mapToGlobal(m.x, m.y);
                                        return panel.vertical ? (look.cfg.position === "left" ? pt.x : -pt.x) : panel.top ? pt.y : -pt.y;
                                    }
                                    onPressed: m => {
                                        start = coordinate(m);
                                        initial = look.cfg.size;
                                        panel.resizeSize = initial;
                                    }
                                    onPositionChanged: m => {
                                        if (pressed)
                                            panel.resizeSize = Math.max(30, Math.min(68, initial + Math.round(coordinate(m) - start)));
                                    }
                                    onReleased: {
                                        const value = panel.resizeSize;
                                        panel.resizeSize = 0;
                                        if (value !== initial)
                                            look.set("size", value);
                                    }
                                    onCanceled: panel.resizeSize = 0
                                }
                            }
                            Repeater {
                                model: panel.displayedItems.recent
                                ToolButton {
                                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                    required property var modelData
                                    width: panel.iconSize
                                    height: width
                                    background: Item {}
                                    Accessible.name: modelData.name + " · " + Tr.t("recent")
                                    contentItem: DockGlyph {
                                        raised: !look.slim && look.cfg.tileFill === "raised"
                                        surface: look.background
                                        ink: look.ink
                                        button: parent
                                        source: Quickshell.iconPath(parent.modelData.icon, true)
                                        edge: look.cfg.position
                                        zoomEnabled: !look.slim && look.cfg.zoom
                                        motion: look.motion
                                    }
                                    onHoveredChanged: panel.tip(this, hovered)
                                    FileDrop {
                                        anchors.fill: parent
                                        helper: root.helper; light: look.light; appId: parent.modelData.id
                                        onContainsDragChanged: { panel.fileHoverCount += containsDrag ? 1 : -1; fileDragGrace.restart() }
                                        onLaunchRequested: if (look.launchMotion) parent.contentItem.bounce()
                                    }
                                    onClicked: {
                                        if (look.launchMotion)
                                            contentItem.bounce();
                                        modelData.execute();
                                    }
                                }
                            }
                            Repeater {
                                model: panel.displayedItems.folders
                                ToolButton {
                                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                    required property string modelData
                                    width: panel.iconSize
                                    height: width
                                    background: Item {}
                                    Accessible.name: modelData
                                    contentItem: DockGlyph {
                                        raised: !look.slim && look.cfg.tileFill === "raised"
                                        surface: look.background
                                        ink: look.ink
                                        button: parent
                                        source: Quickshell.iconPath("folder", true)
                                        edge: look.cfg.position
                                        zoomEnabled: !look.slim && look.cfg.zoom
                                        motion: look.motion
                                    }
                                    onHoveredChanged: panel.tip(this, hovered)
                                    onClicked: {
                                        panel.stackPath = modelData;
                                        stack.parent = this;
                                        stack.open();
                                    }
                                }
                            }
                            Repeater {
                                model: panel.displayedItems.minimized
                                ToolButton {
                                    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                    required property var modelData
                                    width: panel.iconSize
                                    height: width
                                    Accessible.name: modelData.title + " · " + Tr.t("minimized")
                                    contentItem: WindowThumb {
                                        client: parent.modelData
                                        capturing: panel.shown
                                    }
                                    // Whose window it is, on the corner of its thumbnail.
                                    Image {
                                        visible: parent.contentItem.pictured
                                        z: 1
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.margins: -2
                                        width: Math.max(12, Math.round(parent.width * 0.46))
                                        height: width
                                        sourceSize: Qt.size(width * 2, width * 2)
                                        source: Quickshell.iconPath(root.entry(parent.modelData)?.icon || "application-x-executable", true)
                                    }
                                    onHoveredChanged: panel.tip(this, hovered)
                                    onClicked: panel.requestWindow("focus", modelData.address)
                                }
                            }
                        }
                    }
                    // The widgets' place in the row: they are drawn over it, in a group that can span the dock.
                    Item {
                        id: widgetSpace
                        visible: panel.widgetBudget.count > 0
                        width: widgetTiles.implicitWidth
                        height: widgetTiles.implicitHeight
                    }
                    Item {
                        id: endGroup
                        width: endTiles.implicitWidth
                        height: endTiles.implicitHeight
                        PieceSpot { id: endGroupSpot; piece: "settings"; item: endGroup }
                        readonly property real pieceShift: panel.spread ? endGroupSpot.at - panel.naturalStart(endGroup) : 0
                        transform: Translate {
                            x: panel.vertical ? 0 : endGroup.pieceShift
                            y: panel.vertical ? endGroup.pieceShift : 0
                        }
                        Grid {
                            id: endTiles
                            // One line, sized to its items: spare columns would add a trailing gap.
                            rows: panel.vertical ? -1 : 1
                            columns: panel.vertical ? 1 : -1
                            spacing: panel.fit.spacing
                            ToolButton {
                                id: overflowButton
                                HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                visible: panel.overflowItems.length > 0
                                width: panel.iconSize
                                height: width
                                padding: 0
                                hoverEnabled: true
                                text: "+" + panel.overflowItems.length
                                Accessible.name: Tr.t("%1 more dock items").arg(panel.overflowItems.length)
                                onHoveredChanged: panel.tip(this, hovered)
                                onClicked: {
                                    panel.tipTarget = null;
                                    menuHost.anchorPoint = mapToItem(panel.contentItem, width / 2, height / 2);
                                    menuHost.visible = true;
                                    overflowMenu.open();
                                }
                                background: Rectangle {
                                    radius: 8
                                    color: Qt.alpha(look.dockInk, overflowButton.hovered ? 0.13 : 0.07)
                                    border.color: Qt.alpha(look.dockInk, 0.20)
                                }
                                contentItem: Text {
                                    text: overflowButton.text
                                    color: look.dockInk
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                            ToolButton {
                                id: optionsButton
                                HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                background: Rectangle {
                                    radius: 10
                                    opacity: look.glassFinish ? 1 - look.glassOpacity : 0
                                    color: Qt.tint(look.background, Qt.alpha(look.ink, optionsButton.down ? 0.16 : optionsButton.hovered ? 0.10 : 0.04))
                                    border.color: optionsButton.visualFocus ? look.focusAccent : Qt.alpha(look.ink, 0.18)
                                }
                                hoverEnabled: true
                                z: hovered ? 1 : 0
                                padding: 0
                                contentItem: DockGlyph {
                                        raised: !look.slim && look.cfg.tileFill === "raised"
                                        surface: look.background
                                        ink: look.ink
                                    button: optionsButton
                                    source: Quickshell.iconPath("preferences-system", true)
                                    edge: look.cfg.position
                                    zoomEnabled: !look.slim && look.cfg.zoom
                                    motion: look.motion
                                }
                                onHoveredChanged: panel.tip(optionsButton, hovered)
                                width: panel.iconSize
                                height: width
                                Accessible.name: Tr.t("Dock options")
                                PieceGrab { piece: "settings" }
                                onClicked: {
                                    panel.openMenu("", optionsButton);
                                }
                            }
                        }
                    }
                }
                Item {
                    id: widgetGroup
                    visible: panel.widgetBudget.count > 0
                    x: tiles.x + (panel.spread ? 0 : widgetSpace.x)
                    y: tiles.y + (panel.spread ? 0 : widgetSpace.y)
                    width: panel.spread && !panel.vertical ? shelf.width : widgetTiles.implicitWidth
                    height: panel.spread && panel.vertical ? shelf.height : widgetTiles.implicitHeight
                    Grid {
                        id: widgetTiles
                        anchors.fill: panel.spread ? parent : undefined
                        rows: panel.vertical ? -1 : 1
                        columns: panel.vertical ? 1 : -1
                        spacing: panel.fit.spacing + panel.widgetBreak
                        Repeater {
                            id: dockWidgets
                            model: plugins
                            onItemAdded: Qt.callLater(panel.refreshWidgetBudget)
                            onItemRemoved: Qt.callLater(panel.refreshWidgetBudget)
                            delegate: Loader {
                                id: widgetHost
                                required property string pluginId
                                required property string widgetUrl
                                required property string serviceUrl
                                required property string setting
                                required property bool defaultOn
                                readonly property var service: root.services[pluginId] || null
                                active: (look.cfg[setting] ?? defaultOn) && (!serviceUrl || !!service)
                                visible: dockWidgetReady
                                readonly property bool dockWidgetReady: status === Loader.Ready
                                readonly property real dockExtraWidth: item?.dockExtraWidth ?? 0
                                readonly property bool compact: look.slim || panel.fit.compact
                                readonly property bool slim: look.slim
                                readonly property color dockInk: look.dockInk
                                // What the dock has to spare, for what a widget only shows when it fits.
                                readonly property real room: panel.fit.room
                                readonly property bool hostsBar: item?.hostsBar === true
                                onHostsBarChanged: Qt.callLater(panel.refreshWidgetBudget)
                                // In Slim a widget is an icon, unless it draws itself there, as long as it needs.
                                readonly property bool ownsSlim: look.slim && item?.ownsSlim === true
                                readonly property real slimExtra: !ownsSlim ? 0 : (item.slimPieces ?? []).reduce((sum, piece) => sum + piece.size, 0)
                                    + Math.max(0, (panel.vertical ? item.implicitHeight : item.implicitWidth) - panel.preferredIconSize)
                                // For a widget that brings pieces of its own: where they go, and how they are dragged.
                                readonly property Component pieceSpot: panel.pieceSpot
                                readonly property Component pieceGrab: panel.pieceGrab
                                // The whole dock, to stand them on, and where it begins.
                                readonly property Item pieceLayer: widgetGroup
                                readonly property real pieceLayerStart: panel.vertical ? shelf.y : shelf.x
                                PieceSpot { id: widgetSpot; piece: widgetHost.pluginId; item: widgetHost }
                                onSlimExtraChanged: Qt.callLater(panel.refreshWidgetBudget)
                                readonly property var coveredBarWidgets: panel.coveredBarWidgets
                                // Keep the binding alive when the slim face unloads to restore the original opacity.
                                Binding {
                                    target: widgetHost.item
                                    property: "opacity"
                                    when: look.slim && widgetHost.dockWidgetReady && !!slimFace.item?.glyph
                                    value: 0
                                    restoreMode: Binding.RestoreBindingOrValue
                                }
                                // In a segment the capsule is the widget's background; its own face shows on hover and while open.
                                Binding {
                                    target: look.flatTiles && widgetHost.dockWidgetReady && widgetHost.item.keepFace !== true ? widgetHost.item.background ?? null : null
                                    property: "opacity"
                                    value: widgetHost.keepOpen || widgetHost.item?.hovered || widgetHost.item?.visualFocus || widgetHost.item?.receiving ? 1 : 0
                                }
                                Loader {
                                    id: slimFace
                                    anchors.fill: parent
                                    active: look.slim && widgetHost.dockWidgetReady && !widgetHost.ownsSlim
                                    z: 1
                                    sourceComponent: SlimWidget { host: widgetHost }
                                }
                                onDockWidgetReadyChanged: {
                                    panel.widgetDrag = null;
                                    Qt.callLater(panel.refreshWidgetBudget);
                                }
                                onDockExtraWidthChanged: Qt.callLater(panel.refreshWidgetBudget)
                                readonly property bool keepOpen: !!item?.keepOpen
                                readonly property bool ownsDockDrag: item?.ownsDockDrag === true
                                readonly property real reorderShift: panel.spread ? widgetSpot.at - panel.naturalStart(widgetHost) : panel.widgetShift(pluginId)
                                z: panel.widgetDrag?.source === widgetHost || panel.pieceDrag?.id === pluginId ? 3 : 0
                                transform: Translate {
                                    x: panel.vertical ? 0 : widgetHost.reorderShift
                                    y: panel.vertical ? widgetHost.reorderShift : 0
                                }
                                Component.onDestruction: if (panel)
                                    panel.endWidgetDrag(widgetHost, null)
                                MouseArea {
                                    id: reorderGrip
                                    // A tap on the grip opens the tray. A drag transfers the grab to the reorder handler.
                                    onClicked: widgetHost.item?.click?.()
                                    visible: widgetHost.ownsDockDrag && (panel.spread || panel.widgetBudget.count > 1)
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: look.slim ? Math.min(6, Math.floor(parent.height / 3)) : 10
                                    z: 1
                                    hoverEnabled: true
                                    cursorShape: Qt.OpenHandCursor
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 14
                                        height: 2
                                        radius: 1
                                        color: Qt.alpha(widgetHost.ink, reorderGrip.containsMouse ? 0.8 : 0.32)
                                    }
                                }
                                DragHandler {
                                    parent: widgetHost.ownsDockDrag ? reorderGrip : widgetHost
                                    target: null
                                    enabled: widgetHost.dockWidgetReady && (panel.spread || panel.widgetBudget.count > 1) && !panel.fullscreen
                                    acceptedButtons: Qt.LeftButton
                                    cursorShape: Qt.ClosedHandCursor
                                    xAxis.enabled: !panel.vertical
                                    yAxis.enabled: panel.vertical
                                    onActiveTranslationChanged: if (active) {
                                        if (panel.spread) panel.updatePieceDrag(widgetHost.pluginId, activeTranslation);
                                        else panel.updateWidgetDrag(widgetHost, activeTranslation);
                                    }
                                    onGrabChanged: (transition, point) => {
                                        if (panel.spread) {
                                            if (transition === PointerDevice.GrabExclusive) panel.beginPieceDrag(widgetHost.pluginId);
                                            else if (transition === PointerDevice.UngrabExclusive) panel.endPieceDrag(widgetHost.pluginId, true);
                                            else if (transition === PointerDevice.CancelGrabExclusive) panel.endPieceDrag(widgetHost.pluginId, false);
                                            return;
                                        }
                                        if (transition === PointerDevice.GrabExclusive)
                                            panel.beginWidgetDrag(widgetHost);
                                        else if (transition === PointerDevice.UngrabExclusive)
                                            panel.endWidgetDrag(widgetHost, point.scenePosition);
                                        else if (transition === PointerDevice.CancelGrabExclusive)
                                            panel.endWidgetDrag(widgetHost, null);
                                    }
                                }
                                readonly property var cfg: look.cfg
                                readonly property color background: look.background
                                readonly property color surface: look.surface
                                readonly property color accent: look.focusAccent
                                readonly property color ink: look.ink
                                readonly property real panelRadius: look.previewDockRounding
                                readonly property var omarchyShell: root.shell
                                readonly property var barWidgetRegistry: root.barWidgetRegistry
                                readonly property bool flatTiles: look.flatTiles
                                readonly property bool glass: look.panelGlass
                                readonly property real glassOpacity: look.panelGlassFill
                                readonly property int edge: panel.iconSize
                                readonly property int preferredEdge: panel.preferredIconSize
                                readonly property int extent: panel.reach
                                readonly property bool vertical: panel.vertical
                                readonly property bool leftEdge: cfg.position === "left"
                                readonly property bool topEdge: panel.top
                                readonly property bool shown: panel.shown
                                // Windows, workspaces and monitors as the dock sees them, and the monitor this widget is on.
                                readonly property var session: root.state
                                readonly property var monitor: panel.monitor
                                function appFor(client) { return root.appFor(root.key(client)); }
                                function command(...args) { root.cmd(...args); }
                                readonly property int screenWidth: panel.screen.width
                                readonly property int screenHeight: panel.screen.height
                                readonly property int availableWidth: screenWidth - panel.lengthPadding - appGroup.width - endGroup.width - 2 * tiles.spacing
                                    - widgetTiles.children.reduce((sum, c) => sum + (c !== widgetHost && c.visible && c.width > 0 ? c.width + widgetTiles.spacing : 0), 0)
                                function preference(key, fallback) {
                                    return cfg["plugin." + pluginId + ".config." + key] ?? fallback;
                                }
                                function savePreference(key, value) {
                                    if (/^[a-zA-Z0-9_-]+$/.test(key))
                                        look.set("plugin." + pluginId + ".config." + key, value);
                                }
                                function set(key, value) { look.set(key, value); }
                                function tip(target, show) {
                                    if (show) panel.tip(target, true);
                                    else if (panel.tipTarget === target) panel.tipTarget = null;
                                }
                                onWidgetUrlChanged: setSource(widgetUrl, {host: widgetHost})
                            }
                        }
                    }
                }
            }
            // Arranging: a cut between two pieces, a link between two islands, and a way out over the options button.
            component IslandMark: AbstractButton {
                id: mark
                required property string glyph
                required property string tip
                property real middle: 0
                property bool strong: false
                readonly property int size: strong ? panel.iconSize : 22
                width: size
                height: size
                x: panel.vertical ? (panel.width - width) / 2 : middle - width / 2
                y: panel.vertical ? middle - height / 2 : (panel.height - height) / 2
                hoverEnabled: true
                Accessible.name: tip
                onHoveredChanged: panel.tip(mark, hovered)
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: mark.strong ? 10 : height / 2
                    color: Qt.tint(look.background, Qt.alpha(look.focusAccent, mark.strong ? 0.45 : mark.hovered ? 0.6 : 0.25))
                    border.color: Qt.alpha(look.focusAccent, mark.visualFocus || mark.hovered ? 1 : 0.7)
                }
                contentItem: Item {
                    LineIcon {
                        anchors.centerIn: parent
                        width: mark.strong ? 18 : 13
                        height: width
                        name: mark.glyph
                        color: look.ink
                    }
                }
            }
            Item {
                anchors.fill: parent
                visible: look.segments && root.arranging && !panel.pieceDrag && !panel.islandDrag
                Repeater {
                    model: parent.visible ? panel.islandPlan.seams : []
                    IslandMark {
                        required property var modelData
                        glyph: "scissors"
                        tip: Tr.t("Split here")
                        middle: modelData.at
                        onClicked: panel.saveIslands(IslandLayout.split(panel.islands, panel.pieces, panel.islandMetrics, modelData.before))
                    }
                }
                Repeater {
                    model: parent.visible ? panel.islandPlan.boxes.slice(1) : []
                    IslandMark {
                        required property var modelData
                        required property int index
                        readonly property var last: panel.islandPlan.boxes[index]
                        glyph: "link"
                        tip: Tr.t("Join with the island before")
                        // Between two that touch, and on the edge of one that stands away.
                        middle: modelData.start - Math.min(modelData.start - last.start - last.size, 20) / 2
                        onClicked: panel.saveIslands(IslandLayout.join(panel.islands, panel.pieces, panel.islandMetrics, modelData.items[0]))
                    }
                }
                IslandMark {
                    strong: true
                    glyph: "check"
                    tip: Tr.t("Done arranging")
                    middle: panel.pieceStart("settings") + (panel.vertical ? endGroup.height : endGroup.width) - panel.iconSize / 2
                    onClicked: root.arranging = false
                }
            }
            FolderStack {
                id: stack
                surface: look.background
                ink: look.ink
                accent: look.focusAccent
                maxWidth: panel.screen.width - (panel.vertical ? panel.extent : 0) - 14
                maxHeight: panel.screen.height - (panel.vertical ? 0 : panel.reach) - 14
                parent: panel.contentItem
                path: panel.stackPath
                x: panel.vertical ? (look.cfg.position === "left" ? parent.width : -width) : (parent.width - width) / 2
                y: panel.vertical ? (parent.height - height) / 2 : panel.top ? parent.height : -height
            }
            PanelWindow {
                id: menuHost
                screen: panel.screen
                visible: false
                color: "transparent"
                anchors { top: true; bottom: true; left: true; right: true }
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.namespace: "orla-menu"
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
                property point anchorPoint
            }
            Menu {
                id: overflowMenu
                parent: menuHost.contentItem
                popupType: Popup.Item
                modal: true
                dim: false
                width: Math.min(310, panel.screen.width - (panel.vertical ? panel.extent : 0) - 12)
                height: Math.min(implicitHeight, panel.screen.height - (panel.vertical ? 0 : panel.reach) - 8)
                x: panel.vertical ? (look.cfg.position === "left" ? panel.width : menuHost.width - panel.width - width)
                                  : Math.max(0, Math.min(menuHost.width - width, (menuHost.width - panel.width) / 2 + menuHost.anchorPoint.x - width / 2))
                y: panel.vertical ? Math.max(0, Math.min(menuHost.height - height, (menuHost.height - panel.height) / 2 + menuHost.anchorPoint.y - height / 2))
                                  : panel.top ? panel.inset + panel.height : menuHost.height - panel.height - height
                padding: 8
                onClosed: menuHost.visible = false
                background: GlassSurface {
                    radius: 14
                    ink: look.ink
                    background: look.background
                    glass: look.panelGlass
                    glassOpacity: look.panelGlassFill
                }
                Instantiator {
                    model: panel.overflowItems
                    onObjectAdded: (index, object) => overflowMenu.insertItem(index, object)
                    onObjectRemoved: (index, object) => overflowMenu.removeItem(object)
                    delegate: DockOption {
                        required property var modelData
                        ink: look.ink
                        accent: look.focusAccent
                        text: {
                            switch (modelData.kind) {
                            case "app": return root.appFor(modelData.key)?.name || modelData.key;
                            case "recent": return modelData.app.name + " · " + Tr.t("recent");
                            case "window": return modelData.window.title + " · " + Tr.t("minimized");
                            case "folder": return (modelData.path.split("/").filter(Boolean).pop() || "/") + " · " + Tr.t("folder");
                            }
                            return "";
                        }
                        onTriggered: panel.openOverflowItem(modelData)
                    }
                }
            }
            Menu {
                id: menu
                parent: menuHost.contentItem
                x: panel.vertical ? (look.cfg.position === "left" ? panel.width : menuHost.width - panel.width - width)
                                  : Math.max(0, Math.min(menuHost.width - width, (menuHost.width - panel.width) / 2 + menuHost.anchorPoint.x - width / 2))
                y: panel.vertical ? Math.max(0, Math.min(menuHost.height - height, (menuHost.height - panel.height) / 2 + menuHost.anchorPoint.y - height / 2))
                                  : panel.top ? panel.inset + panel.height : menuHost.height - panel.height - height
                modal: true
                dim: false
                onClosed: { menuHost.visible = false; panel.selectedWins = []; }
                onAboutToShow: {
                    panel.documents = [];
                    if (panel.selected) {
                        docReader.running = false;
                        docReader.command = [root.helper, "documents", panel.selected];
                        docReader.running = true;
                    }
                }
                readonly property var selectedApp: panel.selected ? root.appFor(panel.selected) : null
                width: Math.min(panel.screen.width - (panel.vertical ? panel.extent : 0) - 12, panel.selectedWins.length ? 412 : 282)
                height: Math.min(implicitHeight, panel.screen.height - (panel.vertical ? 0 : panel.reach) - 8)
                padding: 8
                delegate: DockOption {
                    ink: look.ink
                    accent: look.focusAccent
                    visible: !subMenu || !!panel.selected
                    hoverEnabled: !subMenu
                }
                component MenuRule: MenuSeparator {
                    implicitHeight: visible ? 9 : 0
                    contentItem: Item {
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: 5
                            height: 1
                            color: Qt.alpha(look.ink, 0.14)
                        }
                    }
                }
                background: GlassSurface {
                    radius: 14
                    ink: look.ink
                    background: look.background
                    glass: look.panelGlass
                    glassOpacity: look.panelGlassFill
                }
                popupType: Popup.Item
                Item {
                    width: menu.availableWidth
                    implicitHeight: 48
                    height: implicitHeight
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 7
                        anchors.rightMargin: 7
                        spacing: 9
                        Image {
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            sourceSize: Qt.size(48, 48)
                            source: Quickshell.iconPath(panel.selected ? menu.selectedApp?.icon || "application-x-executable" : "preferences-system", true)
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                text: panel.selected ? menu.selectedApp?.name || panel.selected : "Orla"
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: look.ink
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                            }
                            Text {
                                visible: panel.selectedWins.length > 0
                                text: Tr.n(panel.selectedWins.length, "1 window", "%1 windows")
                                color: Qt.alpha(look.ink, 0.68)
                                font.pixelSize: 11
                            }
                        }
                    }
                }
                MenuRule {}
                DockOption {
                    ink: look.ink; accent: look.focusAccent
                    visible: panel.selected.length > 0 && !!root.appFor(panel.selected)
                    text: Tr.t("New window")
                    onTriggered: {
                        const tile = appTiles.children.find(child => child.modelData === panel.selected);
                        if (look.launchMotion && tile?.contentItem?.bounce) tile.contentItem.bounce();
                        root.newWindow(root.appFor(panel.selected));
                    }
                }
                Menu {
                    id: recentMenu
                    title: Tr.t("Recent documents")
                    padding: 7
                    width: Math.min(292, panel.screen.width - 12)
                    background: GlassSurface { radius: 12; ink: look.ink; background: look.background; glass: look.panelGlass; glassOpacity: look.panelGlassFill }
                    enabled: panel.documents.length > 0
                    Instantiator {
                        model: panel.documents
                        onObjectAdded: (index, object) => recentMenu.insertItem(index, object)
                        onObjectRemoved: (index, object) => recentMenu.removeItem(object)
                        delegate: DockOption {
                            ink: look.ink; accent: look.focusAccent
                            required property var modelData
                            text: modelData.name
                            onTriggered: root.cmd("open-document", panel.selected, modelData.uri)
                        }
                    }
                }
                MenuRule { visible: panel.selectedWins.length > 0 }
                Instantiator {
                    model: panel.selectedWins
                    onObjectAdded: (index, object) => {
                        for (let i = 0; i < menu.count; ++i) {
                            if (menu.itemAt(i) === windowSectionEnd) {
                                menu.insertItem(i, object);
                                return;
                            }
                        }
                        menu.addItem(object);
                    }
                    onObjectRemoved: (index, object) => menu.removeItem(object)
                    delegate: DockOption {
                        id: windowRow
                        ink: look.ink; accent: look.focusAccent
                        required property var modelData
                        readonly property bool focused: !modelData.parked && modelData.address === root.state.active
                        implicitHeight: 67
                        background: Rectangle {
                            radius: 8
                            color: Qt.alpha(windowRow.focused ? look.focusAccent : look.ink,
                                windowRow.highlighted || windowRow.hovered ? 0.11 : 0.045)
                            border.color: Qt.alpha(windowRow.focused ? look.focusAccent : look.ink, windowRow.focused ? 0.70 : 0.12)
                        }
                        text: modelData.title
                        Accessible.name: text
                        onTriggered: panel.requestWindow("focus", modelData.address)
                        contentItem: RowLayout {
                            spacing: 8
                            WindowThumb {
                                Layout.preferredWidth: 80
                                Layout.preferredHeight: 50
                                client: windowRow.modelData
                                capturing: panel.windowMenuVisible
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 3
                                Text {
                                    Layout.fillWidth: true
                                    text: windowRow.text || Tr.t("Window")
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: look.ink
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    visible: windowRow.modelData.parked || windowRow.focused
                                    text: windowRow.modelData.parked ? Tr.t("Minimized") : Tr.t("Focused")
                                    color: Qt.alpha(look.ink, 0.70)
                                    font.pixelSize: 11
                                }
                            }
                            Button {
                                id: windowAction
                                HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                text: windowRow.modelData.parked ? Tr.t("Restore") : Tr.t("Minimize")
                                Accessible.name: text + " " + windowRow.text
                                padding: 6
                                contentItem: Text {
                                    text: windowAction.text
                                    color: look.ink
                                    font.pixelSize: 11
                                    horizontalAlignment: Text.AlignHCenter
                                }
                                background: Rectangle {
                                    radius: 6
                                    color: Qt.alpha(look.ink, windowAction.hovered ? 0.15 : 0.07)
                                    border.color: windowAction.visualFocus ? look.focusAccent : "transparent"
                                }
                                onClicked: panel.toggleMenuWindow(windowRow.modelData)
                            }
                        }
                    }
                }
                MenuRule { id: windowSectionEnd; visible: panel.selectedWins.length > 0 }
                DockOption {
                    ink: look.ink; accent: look.focusAccent
                    visible: !!panel.selected
                    text: look.cfg.pins.includes(panel.selected) ? Tr.t("Unpin") : Tr.t("Pin")
                    onTriggered: panel.togglePin(panel.selected)
                }
                DockOption {
                    ink: look.ink; accent: look.focusAccent
                    visible: panel.orderedKeys().indexOf(panel.selected) > 0
                    text: Tr.t("Move one position earlier")
                    onTriggered: panel.reorder(panel.selected, panel.orderedKeys().indexOf(panel.selected) - 1)
                }
                Repeater {
                    model: panel.selected ? [] : look.cfg.folders
                    DockOption {
                        ink: look.ink; accent: look.focusAccent
                        required property string modelData
                        text: "📁 " + modelData
                        onTriggered: Quickshell.execDetached(["gio", "open", modelData])
                    }
                }
                DockOption {
                    ink: look.ink; accent: look.focusAccent
                    visible: !panel.selected
                    text: Tr.t("Open trash")
                    onTriggered: Quickshell.execDetached(["gio", "open", "trash:///"])
                }
                DockOption {
                    ink: look.ink; accent: look.focusAccent
                    destructive: true
                    visible: !panel.selected
                    text: Tr.t("Empty trash…")
                    onTriggered: root.cmd("empty")
                }
                MenuRule {}
                DockOption {
                    ink: look.ink; accent: look.focusAccent
                    visible: panel.selectedWins.length > 0
                    destructive: true
                    text: Tr.t("Force quit app…")
                    onTriggered: root.cmd("force", panel.selectedWins[0].address)
                }
                DockOption {
                    ink: look.ink; accent: look.focusAccent
                    visible: !panel.selected && look.segments
                    text: root.arranging ? Tr.t("Done arranging") : Tr.t("Arrange islands")
                    onTriggered: root.arranging = !root.arranging
                }
                DockOption {
                    ink: look.ink; accent: look.focusAccent
                    text: Tr.t("Dock settings…")
                    onTriggered: root.cmd("settings")
                }
            }
        }
    }
    property bool overviewSwitching: false
    function cycleOverview(monitor, workspace, step) {
        if (root.overviewMonitor !== monitor) {
            if (!Quickshell.screens.some(screen => screen.name === monitor))
                return;
            root.overviewWorkspace = workspace;
            root.overviewMonitor = monitor;
        }
        if (overviewLoader.item) {
            root.overviewSwitching = true;
            overviewLoader.item.step(step);
        }
    }
    function commitOverview() {
        if (root.overviewSwitching && overviewLoader.item)
            overviewLoader.item.chooseCurrent();
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom" || !event.data.startsWith("orla-switch,"))
                return;
            const [, action, monitor, workspace] = event.data.split(",");
            if (action === "commit") {
                root.commitOverview();
            } else if (monitor && Number.isInteger(Number(workspace)) && (action === "next" || action === "prev")) {
                root.cycleOverview(monitor, Number(workspace), action === "next" ? 1 : -1);
            }
        }
    }
    IpcHandler {
        target: "orla-overview"
        function toggle(monitor: string, workspace: int): void {
            if (root.overviewMonitor === monitor) {
                root.overviewMonitor = "";
                return;
            }
            if (!Quickshell.screens.some(screen => screen.name === monitor))
                return;
            root.overviewSwitching = false;
            root.overviewWorkspace = workspace;
            root.overviewMonitor = monitor;
        }
        function cycle(monitor: string, workspace: int, step: int): void {
            root.cycleOverview(monitor, workspace, step);
        }
        function commit(): void {
            root.commitOverview();
        }
    }
    onOverviewMonitorChanged: if (!overviewMonitor) overviewSwitching = false
    Loader {
        id: overviewLoader
        readonly property var output: Quickshell.screens.find(screen => screen.name === root.overviewMonitor)
        active: !!output
        sourceComponent: WindowOverview {
            screen: output
            workspace: root.overviewWorkspace
            workspaces: {
                const byId = new Map((root.state.workspaces || []).map(item => [item.id, item]));
                for (const client of root.state.clients) {
                    if (client.origin > 0 && !byId.has(client.origin))
                        byId.set(client.origin, {id: client.origin, name: String(client.origin)});
                }
                if (!byId.has(workspace))
                    byId.set(workspace, {id: workspace, name: String(workspace)});
                return Array.from(byId.values()).sort((a, b) => a.id - b.id);
            }
            // Most recently used first, as in an Alt+Tab switcher; minimized windows last.
            windows: root.state.clients.filter(window => window.origin === workspace && (window.parked || (window.mapped && !window.hidden)))
                .sort((a, b) => Number(a.parked) - Number(b.parked)
                    || ((a.focusHistoryID ?? -1) < 0 ? 1e6 : a.focusHistoryID) - ((b.focusHistoryID ?? -1) < 0 ? 1e6 : b.focusHistoryID)
                    || a.address.localeCompare(b.address))
            onWorkspaceRequested: id => root.overviewWorkspace = id
            activeAddress: root.state.active || ""
            surface: root.look.background
            ink: root.look.ink
            accent: root.look.focusAccent
            // Omarchy's menu scrim from the theme; its default is the background at half strength.
            scrim: Qt.alpha(root.state.visuals?.scrim || root.look.background, root.state.visuals?.scrimAlpha ?? 0.5)
            motion: root.look.motion
            onDismissed: root.overviewMonitor = ""
            onSelected: address => {
                const monitor = root.overviewMonitor;
                const current = root.state.monitors.find(item => item.name === monitor)?.activeWorkspace.id;
                const target = workspace;
                root.overviewMonitor = "";
                if (target === current)
                    root.overviewSelected(monitor, address);
                else
                    root.cmd("overview-focus", address);
            }
        }
    }
    IpcHandler {
        target: "orla-settings"
        function open(): void {
            root.cmd("settings");
        }
        function createWindow(): void {
            settingsLoader.active = false;
            settingsLoader.active = true;
        }
    }
    Loader {
        id: settingsLoader
        active: false
        sourceComponent: Component {
            SettingsWindow {
                id: settingsWindow
                readonly property DockLook look: DockLook {
                    cfg: settingsWindow.cfg
                    visuals: root.state.visuals
                    preview: settingsWindow
                }
                monitors: Quickshell.screens.map(screen => screen.name).sort()
                customized: Monitors.customized(root.cfg, monitor)
                profiles: root.state.profiles
                onProfileRequested: (action, name) => root.cmd("profile", action, name)
                onShareAgain: root.set("monitors", Monitors.shared(root.cfg, monitor))
                catalog: plugins
                visible: true
                cfg: Monitors.merged(root.cfg, monitor)
                lightMode: look.light
                motion: look.motion
                systemAccent: look.focusAccent
                themeInk: look.ink
                glassTop: look.glassTop
                glassBottom: look.glassBottom
                glassFace: look.glassFace
                glassOutline: look.glassOutline
                glassOpacity: look.glassOpacity
                glassTransparency: look.glassTransparency
                panelGlassTransparency: look.panelGlassTransparency
                blurAvailable: !!root.state.visuals?.blur
                dockRounding: look.dockRounding
                dockExtraThickness: look.dockExtraThickness
                color: look.background
                onEdited: (key, value) => root.setFor(monitor, key, value)
                arranging: root.arranging
                onRequested: action => {
                    if (action === "arrange") root.arranging = !root.arranging;
                    else root.cmd(action);
                }
            }
        }
    }
}
