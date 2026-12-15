import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// One per session: keeps Omarchy's active bar in step with the "replace the top bar" option,
// and opens the status center from a shortcut (`omarchy-shell orla-status toggle`).
Item {
    id: service
    required property var host
    readonly property bool replaceTopBar: host.cfg["plugin.orla.status.config.replaceTopBar"] === true
    // The monitor whose status center is open; empty when none is.
    property string openOn: ""

    function syncBar() {
        Quickshell.execDetached([host.helper, "status-bar", replaceTopBar ? "on" : "off"]);
    }
    onReplaceTopBarChanged: syncBar()
    Component.onCompleted: syncBar()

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
