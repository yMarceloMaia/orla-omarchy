import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One of the bar's own widgets, given a bar API the way Omarchy's bar gives it one. Sized by the widget: across the
// bar it is as thick as the bar, along it as long as the widget asks.
Item {
    id: slot
    // The status center it belongs to.
    required property var center
    required property var entry
    // Nothing is built, so none of its watchers run, until it is wanted.
    property bool wanted: true
    // Which edge the widget believes its bar is on, and how far from it panels open.
    property string position: "bottom"
    property int thickness: 0
    property bool vertical: false
    property color foreground: center.host.ink
    property bool trayOpen: false
    // How often to ask for the state of a toggle that also changes elsewhere; 0 asks only after a press.
    property int pollInterval: 0
    readonly property int barSize: vertical ? Style.bar.sizeVertical : Style.bar.sizeHorizontal
    property var api: null
    property Item widget: null
    // A widget with nothing to show (an indicator that is off, a device that is not plugged in) stays out.
    readonly property bool showing: !!widget && widget.visible !== false && ((vertical ? widget.implicitHeight : widget.implicitWidth) ?? 0) > 3
    signal hinted(Item target, string text)

    width: vertical ? barSize : widget?.implicitWidth ?? 0
    height: vertical ? widget?.implicitHeight ?? 0 : barSize

    function refresh() { widget?.refresh?.(); }
    // Omarchy tells the bar's own copy when a toggle changes, not this one: ask again after a press.
    function settle() { if (entry.toggle) settling.restart(); }
    Timer {
        id: settling
        interval: 1200
        onTriggered: slot.refresh()
    }
    // The recorder and the reminders also change elsewhere; the rest is not polled, since some of those checks are logged.
    Timer {
        running: slot.pollInterval > 0 && !!slot.widget && ["ScreenRecording", "Reminder"].includes(slot.entry.toggle)
        interval: Math.max(1000, slot.pollInterval)
        repeat: true
        onTriggered: slot.refresh()
    }

    Component.onCompleted: {
        // Not a child of this item: the widget still calls it while it is taken down.
        api = center.barApi.createObject(center, {
            slot: slot,
            pluginId: entry.widget,
            moduleName: entry.widget,
            shell: center.widgetShell,
            background: center.host.background,
            urgent: Commons.Color.bar.active,
            fontFamily: Style.font.family,
            _run: command => {
                Util.execDetached(command);
                slot.settle();
            },
            _showTooltip: (target, text) => slot.hinted(target, text),
            _hideTooltip: () => slot.hinted(null, ""),
            _requestPopout: owner => center.requestPopout(slot.api, owner),
            _releasePopout: owner => center.releasePopout(slot.api, owner),
            _moduleWidgets: id => center.widgetsOf(id)
        });
        api.foreground = Qt.binding(() => slot.foreground);
        api.barForeground = Qt.binding(() => slot.foreground);
        api.vertical = Qt.binding(() => slot.vertical);
        api.position = Qt.binding(() => slot.position);
        api.barSize = Qt.binding(() => slot.barSize);
        api.traySectionPopoutOpen = Qt.binding(() => slot.trayOpen);
        api.activePopout = Qt.binding(() => center.popoutApi === slot.api ? center.popoutOwner
            : (center.popoutOwner ? slot.api.foreignPopoutMarker : null));
        ready = true;
    }
    Component.onDestruction: {
        if (!api) return;
        if (center.popoutApi === api) center.releasePopout(api, center.popoutOwner);
        api.destroy();
    }
    property bool ready: false
    readonly property var source: ready && wanted ? center.registry?.widgets?.[entry.widget]?.component ?? null : null
    // Created by hand rather than by a Loader, which cannot pass a component its first values: a toggle has to
    // start out limited to its own item, or it would probe all of them.
    onSourceChanged: {
        widget?.destroy();
        widget = source?.createObject(slot, entry.toggle ? {settings: entry.settings} : {}) ?? null;
        if (!widget)
            return;
        if ("fixedEdge" in widget) widget.fixedEdge = "center";
        if ("moduleName" in widget) widget.moduleName = entry.widget;
        if (!entry.toggle && "settings" in widget) widget.settings = entry.settings;
        if ("bar" in widget) widget.bar = api;
    }
    Binding { target: slot.widget; property: "width"; value: slot.width }
    Binding { target: slot.widget; property: "height"; value: slot.height }
}
