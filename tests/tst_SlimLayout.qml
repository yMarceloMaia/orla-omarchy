import QtQuick
import QtTest
import "../SlimLayout.js" as Slim

TestCase {
    name: "SlimLayout"
    readonly property var pieces: [{id: "apps", size: 100, home: "left"}, {id: "clock", size: 60, tight: true, home: "center"}, {id: "audio", size: 20, tight: true, home: "right"}, {id: "off", size: 0, tight: true, home: "right"}, {id: "settings", size: 20}]
    function at(layout, length) { return Slim.place(layout, pieces, length ?? 1000, 8, 6); }

    readonly property var gathered: ({center: []})
    function test_gathered_in_the_center() {
        const layout = Slim.regions(gathered, pieces);
        compare(layout.center, ["apps", "clock", "audio", "off", "settings"]);
        // 100 + 6 + 60 + 0 + 20 + 6 + 20 = 212
        compare(at(layout), {apps: 394, clock: 500, audio: 560, settings: 586});
    }
    function test_starts_like_the_bar() {
        const layout = Slim.regions(null, pieces);
        compare(layout, {left: ["apps"], center: ["clock"], right: ["audio", "off", "settings"]});
        compare(at(layout), {apps: 8, clock: 470, audio: 946, settings: 972});
    }
    function test_center_gives_way_to_a_long_side() {
        const layout = {left: ["apps"], center: ["clock"], right: ["settings"]};
        compare(at(layout, 230).clock, 114);
    }
    function test_saved_layout_is_repaired() {
        const layout = Slim.regions({left: ["clock", "clock", 3, "gone"], right: "x", center: ["apps"]}, pieces);
        compare(layout, {left: ["clock", "audio", "off", "settings", "gone"], center: ["apps"], right: []});
        verify(!("gone" in at(layout)));
        compare(Slim.regions("nonsense", pieces), Slim.regions(null, pieces));
    }
    function test_drop_reaches_every_region() {
        const layout = Slim.regions(gathered, pieces);
        const drop = middle => Slim.drop(layout, pieces, "audio", middle, 1000, 8, 6);
        compare(drop(10).left, ["audio"]);
        compare(drop(995).right, ["audio"]);
        compare(drop(200).left, ["audio"]);
        compare(drop(400).center, ["audio", "apps", "clock", "off", "settings"]);
        compare(drop(570).center, ["apps", "clock", "audio", "off", "settings"]);
    }
    function test_drop_stays_in_the_middle_where_told() {
        const layout = Slim.regions(gathered, pieces);
        const drop = (id, middle) => Slim.drop(layout, pieces, id, middle, 240, 14, 6, ["center"]);
        compare(drop("audio", 10), {left: [], center: ["audio", "apps", "clock", "off", "settings"], right: []});
        compare(drop("settings", 10).center, ["settings", "apps", "clock", "audio", "off"]);
        compare(drop("apps", 190).center, ["clock", "audio", "off", "settings", "apps"]);
    }
    function test_short_drag_preserves_hidden_neighbour() {
        const layout = Slim.regions(gathered, pieces);
        const middle = at(layout).settings + 10;
        compare(Slim.drop(layout, pieces, "settings", middle - 2, 1000, 8, 6), layout);
        compare(Slim.drop(layout, pieces, "off", 10, 1000, 8, 6), layout);
    }
    function test_drop_orders_within_a_side() {
        const layout = {left: ["apps", "clock"], center: [], right: ["audio", "settings"]};
        compare(Slim.drop(layout, pieces, "audio", 20, 1000, 8, 6).left, ["audio", "apps", "clock"]);
        compare(Slim.drop(layout, pieces, "audio", 190, 1000, 8, 6).left, ["apps", "clock", "audio"]);
        compare(Slim.drop(layout, pieces, "audio", 500, 1000, 8, 6).center, ["audio"]);
        compare(Slim.drop(layout, pieces, "audio", 990, 1000, 8, 6).right, ["settings", "audio"]);
    }
}
