import QtQuick
import QtTest
import "../Monitors.js" as Monitors

TestCase {
    name: "Monitors"
    readonly property var cfg: ({size: 46, dockLayout: "bar", pins: ["a"], monitors: {"DP-1": {size: 30, pins: ["b"], "plugin.x.enabled": true}, "HDMI": "nonsense"}})

    function test_own_settings_go_over_the_shared_ones() {
        const wide = Monitors.merged(cfg, "DP-1");
        compare([wide.size, wide.dockLayout, wide["plugin.x.enabled"]], [30, "bar", true]);
        // Pins are shared, whatever the file says.
        compare(wide.pins, ["a"]);
        for (const name of ["", "eDP-1", "HDMI"]) compare(Monitors.merged(cfg, name).size, 46);
        compare(Monitors.merged({size: 1}, "DP-1").size, 1);
    }
    function test_sharing_again_leaves_the_others() {
        compare(Monitors.shared({monitors: {A: {size: 40}, B: {size: 50}}}, "A"), {B: {size: 50}});
        compare(Monitors.shared({}, "A"), {});
    }
    function test_customized() {
        compare(["DP-1", "eDP-1", "HDMI", ""].map(name => Monitors.customized(cfg, name)), [true, false, false, false]);
    }
    function test_changes_leave_the_original_alone() {
        const next = Monitors.changed(cfg, "eDP-1", "position", "left");
        compare(next["eDP-1"], {position: "left"});
        compare(next["DP-1"].size, 30);
        verify(!("eDP-1" in cfg.monitors));
        compare(Monitors.changed({monitors: {a: {size: 3}}}, "a", "size", undefined), {});
        compare(Monitors.changed({}, "a", "size", 9), {a: {size: 9}});
    }
    function test_a_service_runs_if_any_monitor_wants_it() {
        compare([Monitors.anywhere(cfg, "plugin.x.enabled", false), Monitors.anywhere(cfg, "plugin.y.enabled", false), Monitors.anywhere({}, "k", true)], [true, false, true]);
    }
    function test_which_can_differ() {
        compare(["size", "plugin.orla.clock.enabled", "plugin.orla.clock.config.x", "pins", "reduceMotion"].map(Monitors.canDiffer), [true, true, false, false, false]);
    }
}
