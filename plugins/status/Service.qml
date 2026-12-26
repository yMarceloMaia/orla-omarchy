import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Bar visibility changes only on an explicit settings action, never on load.
Item {
    id: service
    required property var host
    // The monitor whose status center is open; empty when none is.
    property string openOn: ""

    // Status centers open right now, one per monitor at most.
    property int watchers: 0
    onWatchersChanged: if (watchers > 0) refresh()
    // Slim docks that show the bar's widgets all the time.
    property int inlines: 0
    onInlinesChanged: if (inlines > 0) refresh()

    // Omarchy hands these services to bar plugins only. Their state and switches are also calls any session command
    // can make, so the bar's toggles work here through stand-ins with the same properties and functions.
    function serviceFor(id) {
        return {"omarchy.idle": idle, "omarchy.nightlight": nightlight, "omarchy.notifications": notifications, "omarchy.system-update": update}[id] ?? null;
    }
    QtObject {
        id: idle
        property bool stayAwake: false
        function setIdleEnabled(value) {
            stayAwake = !value;
            service.call("idle", value ? "enable" : "disable");
        }
    }
    QtObject {
        id: nightlight
        property bool enabled: false
        function setNightlight(value) {
            enabled = value;
            service.call("nightlight", value ? "enable" : "disable");
        }
    }
    QtObject {
        id: notifications
        property bool doNotDisturb: false
        function setDoNotDisturb(value) {
            doNotDisturb = value;
            service.call("notifications", "setDnd", value ? "on" : "off");
        }
    }
    QtObject {
        id: update
        property bool updateAvailable: false
        property double checked: 0
    }
    function call(...args) {
        // The switch shows its new state at once; the next reading confirms it.
        Quickshell.execDetached(["omarchy-shell", "-q", ...args]);
        settle.restart();
    }
    function refresh() {
        if (!settle.running)
            reader.running = true;
        if (Date.now() - update.checked > 6 * 3600000)
            updateCheck.running = true;
    }
    Timer {
        id: settle
        interval: 1200
        onTriggered: service.refresh()
    }
    Timer {
        running: service.watchers > 0 || service.inlines > 0
        interval: service.watchers > 0 ? 3000 : 60000
        repeat: true
        onTriggered: service.refresh()
    }
    // Do not disturb and stay awake leave a trace on disk: on the dock they follow it, and only the night light waits
    // for the slow reading above.
    Instantiator {
        model: service.inlines > 0 ? ["notifications/quiet.json", "indicators"] : []
        FileView {
            required property string modelData
            path: Quickshell.env("HOME") + "/.local/state/omarchy/" + modelData
            watchChanges: true
            printErrors: false
            onFileChanged: {
                reload();
                service.refresh();
            }
        }
    }
    Process {
        id: reader
        command: ["sh", "-c", "for call in 'idle status' 'nightlight status' 'notifications isDnd'; do printf '%s\\t%s\\n' \"$call\" \"$(omarchy-shell $call 2>/dev/null | head -n 1)\"; done"]
        stdout: SplitParser {
            onRead: line => {
                const [call, answer] = line.split("\t");
                // A click made while this was being read is newer.
                if (!answer || settle.running)
                    return;
                try {
                    if (call === "idle status")
                        idle.stayAwake = JSON.parse(answer).stayAwake === true;
                    else if (call === "nightlight status")
                        nightlight.enabled = JSON.parse(answer).enabled === true;
                    else
                        notifications.doNotDisturb = answer.trim() === "on";
                } catch (_) {}
            }
        }
    }
    Process {
        id: updateCheck
        command: ["omarchy-update-available"]
        onExited: code => {
            update.updateAvailable = code === 0;
            update.checked = Date.now();
        }
    }

    IpcHandler {
        target: "orla-status"
        function toggle(): void {
            const monitor = Hyprland.focusedMonitor?.name || "";
            service.openOn = service.openOn === monitor ? "" : monitor;
        }
        function close(): void {
            service.openOn = "";
        }
    }
}
