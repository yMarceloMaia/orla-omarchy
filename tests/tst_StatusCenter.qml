import QtQuick
import QtTest
import "../plugins/status/Status.js" as Status

TestCase {
    name: "StatusCenter"
    readonly property var widgets: ({
        "omarchy.network": {metadata: {displayName: "Network", category: "Network"}},
        "omarchy.audio": {metadata: {displayName: "Audio", category: "Audio", description: "Volume slider"}},
        "me.keys": {metadata: {name: "Keys", category: "Hardware"}},
        "me.other": {},
        "omarchy.clock": {},
        "x.workspaces": {}
    })
    readonly property var all: Status.entries({right: ["me.other", {id: "omarchy.audio", step: 5}, "missing"], left: ["omarchy.clock", "x.workspaces", "me.keys"], custom: ["omarchy.network"]}, widgets, ["omarchy.clock"])

    function names(sections) { return sections.map(section => section.name + ":" + section.entries.map(entry => entry.name).join("+")).join(); }

    function test_entries() {
        compare(all.map(entry => entry.id).join(), "me.keys,me.other,omarchy.audio,omarchy.network");
        compare(all[2].settings.step, 5);
        compare(all[1].name, "me.other");
        compare(Status.entries({}, undefined, []).length, 0);
    }
    function test_sections() {
        compare(names(Status.sections(all, [])), "Connections:Network,Sound and media:Audio,System:Keys,More:me.other");
        compare(names(Status.sections(all, ["omarchy.audio", "gone", "me.keys"])), "Pinned:Audio+Keys,Connections:Network,More:me.other");
    }
    function test_toggles() {
        const meta = {metadata: {displayName: "Indicators", category: "Status", schema: [{key: "items", options: [{value: "Dnd", label: "Do not disturb"}, {value: "NightLight", label: "Night light"}]}]}};
        const all = Status.entries({center: ["omarchy.indicators"]}, {"omarchy.indicators": meta}, []);
        compare(all.map(entry => entry.id + "=" + entry.name).join(), "omarchy.indicators#Dnd=Do not disturb,omarchy.indicators#NightLight=Night light");
        compare(all[0].widget, "omarchy.indicators");
        compare(JSON.stringify(all[0].settings), '{"items":["Dnd"],"alwaysShow":true}');
        const chosen = Status.entries({center: [{id: "omarchy.indicators", items: [{id: "NightLight", x: 1}]}]}, {"omarchy.indicators": meta}, []);
        compare(chosen.map(entry => entry.toggle).join(), "NightLight");
        compare(Status.sections(all, [])[0].name, "Quick toggles");
        compare(Status.entries({center: ["omarchy.indicators"]}, {"omarchy.indicators": {}}, []).length, 1);
        compare(Status.state(all[0], true, "Allow"), "On");
        compare(Status.state({toggle: "Reminder"}, false, ""), "None set");
    }
    function test_live() {
        compare(Status.live(["Home 5G\n192.168.0.12"], "Network"), "Home 5G · 192.168.0.12");
        compare(Status.live(["Mouse · Battery 82%"], "Mouse"), "Battery 82%");
        compare(Status.live(["Microphone is live"], "Microphone"), "Microphone is live");
        compare(Status.live(["Audio", "", undefined], "Audio"), "");
        compare(Status.live(["Telegram", "Discord", "Telegram"], "Tray"), "Telegram, Discord");
    }
    function test_search() {
        verify(Status.matches(all[2], "Muted", "vol MUTED"));
        verify(!Status.matches(all[2], "", "network"));
        verify(Status.matches(all[2], "", ""));
    }
    function test_span() {
        compare(Status.span(27, 189, 8, 3), 1);
        compare(Status.span(135, 189, 8, 3), 2);
        compare(Status.span(900, 189, 8, 3), 3);
    }
    function test_step() {
        const card = (x, y) => ({x, y, width: 100, height: 50});
        const grid = [card(0, 0), card(110, 0), card(220, 0), card(0, 90), card(110, 90)];
        compare(Status.step(grid, 1, 0, 1), 4);
        compare(Status.step(grid, 2, 0, 1), 4);
        compare(Status.step(grid, 3, 0, -1), 0);
        compare(Status.step(grid, 0, 0, -1), -1);
        compare(Status.step(grid, 2, 1, 0), 3);
        compare(Status.step(grid, 4, 1, 0), -1);
        compare(Status.step(grid, -1, 0, 1), 0);
    }

    function test_inline_is_the_bar_without_what_the_dock_has() {
        const widgets = {};
        for (const id of ["omarchy.menu", "omarchy.workspaces", "omarchy.clock", "omarchy.audio", "omarchy.power"])
            widgets[id] = {metadata: {}};
        widgets["omarchy.indicators"] = {metadata: {schema: [{key: "items", options: [{value: "Dnd", label: "Do not disturb"}, {value: "StayAwake"}]}]}};
        const layout = {right: ["omarchy.audio", "omarchy.power"], left: ["omarchy.menu", "omarchy.workspaces"], center: [{id: "omarchy.clock"}, "omarchy.indicators"]};
        const ids = (covered, hidden) => Status.inline(layout, widgets, covered, hidden).map(entry => entry.id);
        compare(ids([], []), ["omarchy.workspaces", "omarchy.clock", "omarchy.indicators#Dnd", "omarchy.indicators#StayAwake", "omarchy.audio", "omarchy.power"]);
        compare(ids(["omarchy.workspaces", "omarchy.clock"], ["omarchy.audio", "omarchy.indicators#Dnd"]), ["omarchy.indicators#StayAwake", "omarchy.power"]);
        const toggle = Status.inline(layout, widgets, [], []).find(entry => entry.toggle);
        compare(toggle.settings.alwaysShow, false);
        verify(!Status.entries(layout, widgets, []).some(entry => entry.id === "omarchy.workspaces"));
    }

    function test_chosen_keep_the_order_they_were_chosen_in() {
        const entries = [{id: "a", settings: {}}, {id: "b", settings: {x: 1}}, {id: "c", settings: {}}];
        compare(Status.chosen(entries, ["c", "gone", "a"]).map(entry => entry.id), ["c", "a"]);
        verify(Status.chosen(entries, ["b"])[0].key !== Status.chosen([{id: "b", settings: {x: 2}}], ["b"])[0].key);
    }
}
