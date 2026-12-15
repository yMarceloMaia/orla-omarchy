import QtQuick
import Quickshell.Hyprland
import Quickshell.Io

// Bar visibility changes only on an explicit settings action, never on load.
Item {
    id: service
    required property var host
    // The monitor whose status center is open; empty when none is.
    property string openOn: ""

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
