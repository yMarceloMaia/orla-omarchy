import QtQuick
import QtTest
import "../IslandLayout.js" as Islands

TestCase {
    name: "IslandLayout"
    readonly property var metrics: ({length: 1000, margin: 10, pad: 8, gap: 8, spacing: 10})
    readonly property var pieces: [{id: "apps", size: 200}, {id: "a", size: 40}, {id: "b", size: 60}, {id: "off", size: 0}, {id: "c", size: 50}, {id: "settings", size: 40}]
    readonly property var ids: pieces.map(piece => piece.id)
    readonly property var fresh: Islands.islands(null, ids)

    function shape(layout) { return layout.map(island => island.items.join("+")).join(" | "); }
    function starts(layout, more) { return Islands.place(layout, pieces, Object.assign({}, metrics, more)).boxes.map(box => box.start); }
    // No two islands closer than the gap, all of them on the dock.
    function sound(layout, more) {
        const m = Object.assign({}, metrics, more), boxes = Islands.place(layout, pieces, m).boxes;
        boxes.forEach((box, i) => {
            verify(box.start >= m.margin - 1, "off the start");
            verify(box.start + box.size <= m.length - m.margin + 1, "off the end");
            if (i) verify(box.start >= boxes[i - 1].start + boxes[i - 1].size + m.gap - 1, "overlap");
        });
    }

    function test_starts_as_three_in_the_middle() {
        compare(shape(fresh), "apps | a+b+off+c | settings");
        // 216 + 8 + (40+60+50+20+16=186) + 8 + 56 = 474
        compare(starts(fresh), [263, 487, 681]);
        const spots = Islands.place(fresh, pieces, metrics);
        compare(spots.starts, {apps: 271, a: 495, b: 545, c: 615, settings: 689});
        compare(spots.seams, [{before: "b", at: 540}, {before: "c", at: 610}]);
    }
    function test_split_and_join_undo_each_other() {
        const cut = Islands.split(fresh, pieces, metrics, "b");
        compare(shape(cut), "apps | a | b+off+c | settings");
        sound(cut);
        compare(shape(Islands.join(cut, pieces, metrics, "b")), shape(fresh));
        compare(Islands.split(fresh, pieces, metrics, "a"), fresh);
        compare(Islands.join(fresh, pieces, metrics, "apps"), fresh);
    }
    function test_moved_islands_stay_where_they_are_left() {
        const moved = Islands.move(fresh, pieces, metrics, 0, 10);
        compare(starts(moved), [10, 487, 681]);
        compare(moved[0].at, 0);
        const across = Islands.move(moved, pieces, metrics, 0, 774);
        compare(shape(across), "a+b+off+c | settings | apps");
        compare(starts(across), [487, 681, 774]);
        // Saved and read back.
        compare(starts(Islands.islands(JSON.parse(JSON.stringify(across)), ids)), [487, 681, 774]);
    }
    function test_ends_stay_ends_on_any_monitor() {
        const ends = Islands.move(Islands.move(fresh, pieces, metrics, 0, 10), pieces, metrics, 2, 934);
        for (const length of [700, 1920, 3440]) {
            const at = starts(ends, {length});
            compare(at[0], 10);
            compare(at[2], length - 10 - 56);
            sound(ends, {length});
        }
    }
    function test_one_in_the_corner_and_the_rest_in_the_middle() {
        const layout = Islands.islands([{items: ["c"], at: 1}, {items: ["apps"]}, {items: ["a", "b", "off"]}, {items: ["settings"]}], ids);
        for (const length of [600, 1000, 3440]) sound(layout, {length});
        const boxes = Islands.place(layout, pieces, Object.assign({}, metrics, {length: 3440})).boxes;
        compare(boxes.map(box => box.items.join("+")), ["apps", "a+b", "settings", "c"]);
        // 216 + 8 + 126 + 8 + 56 = 414 in the middle, 66 against the end
        compare(boxes.map(box => box.start), [1513, 1737, 1871, 3364]);
    }
    function test_split_keeps_the_rest_in_place() {
        const placed = Islands.move(fresh, pieces, metrics, 0, 10);
        const cut = Islands.split(placed, pieces, metrics, "b");
        compare(shape(cut), "apps | a | b+off+c | settings");
        compare(starts(cut).slice(0, 2), [10, 487]);
        sound(cut);
        const joined = Islands.join(cut, pieces, metrics, "b");
        compare(starts(joined).slice(0, 2), [10, 487]);
    }
    function test_drop_in_empty_space_makes_an_island() {
        const out = Islands.drop(fresh, pieces, metrics, "b", 900, 24);
        compare(shape(out), "apps | a+off+c | settings | b");
        const at = starts(out);
        compare([at[0], at[1], at[3]], [263, 487, 862]);
        compare(shape(Islands.drop(out, pieces, metrics, "b", 100, 24)), "b | apps | a+off+c | settings");
    }
    function test_drop_into_another_island() {
        compare(shape(Islands.drop(fresh, pieces, metrics, "apps", 560, 24)), "a+apps+b+off+c | settings");
        compare(shape(Islands.drop(fresh, pieces, metrics, "a", 265, 24)), "a+apps | b+off+c | settings");
        compare(shape(Islands.drop(fresh, pieces, metrics, "c", 500, 24)), "apps | c+a+b+off | settings");
        verify(Islands.drop(fresh, pieces, metrics, "c", 500, 24).every(island => island.at === null));
        const placed = Islands.move(fresh, pieces, metrics, 0, 10);
        const joined = Islands.drop(placed, pieces, metrics, "settings", 600, 24);
        compare(shape(joined), "apps | a+b+off+settings+c");
        compare(starts(joined), [10, 487]);
    }
    function test_drop_past_the_last_piece() {
        // From the middle, to the right of the options button.
        compare(shape(Islands.drop(fresh, pieces, metrics, "c", 740, 24)), "apps | a+b+off | settings+c");
        // With that button against the end there is no room beyond it: as far as the pointer goes has to be enough.
        const ends = Islands.move(fresh, pieces, metrics, 2, 934);
        const joined = Islands.drop(ends, pieces, metrics, "c", 1000 - 25, 24);
        compare(shape(joined), "apps | a+b+off | settings+c");
        sound(joined);
        // Also for one wider than the button, whose middle never gets past it.
        const wide = pieces.map(piece => piece.id === "c" ? {id: "c", size: 120} : piece);
        const last = Islands.drop(Islands.move(fresh, wide, metrics, 2, 934), wide, metrics, "c", 1000 - 60, 24);
        compare(shape(last), "apps | a+b+off | settings+c");
        verify(shape(Islands.drop(Islands.move(fresh, wide, metrics, 2, 934), wide, metrics, "c", 915, 24)).endsWith("c+settings"));
        const first = Islands.move(fresh, pieces, metrics, 0, 10);
        compare(shape(Islands.drop(first, pieces, metrics, "c", 25, 24)).split(" | ")[0], "c+apps");
    }
    function test_crowded_dock_has_no_overlap() {
        const all = ids.map((id, i) => ({items: [id], at: 0.5}));
        for (const length of [530, 600, 1000]) sound(all, {length});
    }
    function test_saved_layout_is_repaired() {
        // Twice in the list, not a name, and islands with nothing in them.
        const messy = Islands.islands([{items: ["b", "b", 3, "gone"], at: 7}, {items: []}, null, {items: ["apps", "b"], at: 0.2}], ids);
        compare(messy.length, 2);
        compare(messy[0].at, 1);
        compare([].concat(...messy.map(island => island.items)).sort(), ids.concat("gone").sort());
        verify(!("gone" in Islands.place(messy, pieces, metrics).starts));
        // New pieces join their neighbour.
        compare(messy[1].items.slice(0, 2), ["apps", "a"]);
        compare(shape(Islands.islands({}, ids)), shape(fresh));
    }
}
