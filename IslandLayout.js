.pragma library

// The Segments dock: islands along the edge, each holding some of the dock's pieces (the apps, a widget, the options
// button). An island is { items, at }, where `at` is how far along its free room it sits: 0 against one end, 1 against
// the other. That way a layout made on a wide monitor still makes sense on a narrow one. Those without `at` stand
// together in the middle.
// `metrics` is { length, margin, pad, gap, spacing }: the dock, its ends, an island's padding, the least room between
// two islands and the room between two pieces.

// The saved islands with the pieces there are now. A new piece joins its neighbour; one that is missing keeps its place.
function islands(saved, ids) {
    const seen = new Set();
    const out = (Array.isArray(saved) ? saved : []).map(island => ({
        items: (Array.isArray(island?.items) ? island.items : []).filter(id => typeof id === "string" && !seen.has(id) && seen.add(id)),
        at: Number.isFinite(island?.at) ? Math.max(0, Math.min(1, island.at)) : null
    })).filter(island => island.items.length);
    if (!out.length)
        return [["apps"], ids.filter(id => id !== "apps" && id !== "settings"), ["settings"]].filter(items => items.length).map(items => ({items, at: null}));
    ids.forEach((id, index) => {
        if (seen.has(id)) return;
        seen.add(id);
        const home = out.find(island => island.items.includes(ids[index - 1])) ?? out[0];
        home.items.splice(home.items.indexOf(ids[index - 1]) + 1, 0, id);
    });
    return out;
}

function sizesOf(pieces) {
    return new Map(pieces.filter(piece => piece.size > 0).map(piece => [piece.id, piece.size]));
}
function lengthOf(island, sizes, metrics) {
    const shown = island.items.filter(id => sizes.has(id));
    return shown.length ? shown.reduce((sum, id) => sum + sizes.get(id), 0) + (shown.length - 1) * metrics.spacing + 2 * metrics.pad : 0;
}

// Keeps islands apart and on the dock, moving each as little as that takes. The one at `held` moves last.
function settle(boxes, metrics, held) {
    const {length, margin, gap} = metrics;
    const push = from => {
        for (let i = from + 1; i < boxes.length; i++) boxes[i].start = Math.max(boxes[i].start, boxes[i - 1].start + boxes[i - 1].size + gap);
    };
    const pull = from => {
        for (let i = from - 1; i >= 0; i--) boxes[i].start = Math.min(boxes[i].start, boxes[i + 1].start - gap - boxes[i].size);
    };
    const last = boxes.length - 1;
    if (last < 0) return boxes;
    push(held ?? 0);
    pull(held ?? 0);
    const over = boxes[last].start + boxes[last].size - (length - margin);
    if (over > 0) {
        boxes[last].start -= over;
        pull(last);
    }
    if (boxes[0].start < margin) {
        boxes[0].start = margin;
        push(0);
    }
    return boxes;
}

// Where everything goes: `boxes` for the islands, `starts` for the pieces and `seams` between two pieces of an island.
function place(layout, pieces, metrics, heldItem) {
    const sizes = sizesOf(pieces);
    const boxes = layout.map((island, index) => ({index, items: island.items.filter(id => sizes.has(id)), size: lengthOf(island, sizes, metrics), at: island.at}))
        .filter(box => box.size > 0);
    const together = boxes.filter(box => box.at === null);
    let next = (metrics.length - together.reduce((sum, box) => sum + box.size, 0) - Math.max(0, together.length - 1) * metrics.gap) / 2;
    for (const box of boxes) {
        if (box.at === null) {
            box.start = next;
            next += box.size + metrics.gap;
        } else box.start = metrics.margin + box.at * Math.max(0, metrics.length - 2 * metrics.margin - box.size);
    }
    boxes.sort((a, b) => a.start - b.start);
    const held = heldItem ? boxes.findIndex(box => box.items.includes(heldItem)) : -1;
    settle(boxes, metrics, held < 0 ? null : held);
    const starts = {}, seams = [];
    for (const box of boxes) {
        box.start = Math.round(box.start);
        let start = box.start + metrics.pad;
        box.items.forEach((id, index) => {
            if (index > 0) seams.push({before: id, at: start - metrics.spacing / 2});
            starts[id] = start;
            start += sizes.get(id) + metrics.spacing;
        });
    }
    return {boxes, starts, seams};
}

// The same islands with the places they have on screen, but for those in `moved` (index -> start), in the order they
// stand. Islands with nothing to show stay where they were.
function pin(layout, pieces, metrics, moved) {
    const sizes = sizesOf(pieces);
    const spots = new Map(place(layout, pieces, metrics).boxes.map(box => [box.index, box.start]));
    let last = 0;
    return layout.map((island, index) => {
        const size = lengthOf(island, sizes, metrics);
        const room = metrics.length - 2 * metrics.margin - size;
        const start = moved?.[index] ?? spots.get(index);
        const at = size > 0 && room > 0 ? Math.max(0, Math.min(1, (start - metrics.margin) / room)) : island.at ?? last;
        const middle = size > 0 ? start + size / 2 : last;
        last = middle;
        return {items: island.items, at, middle};
    }).sort((a, b) => a.middle - b.middle).map(({items, at}) => ({items, at}));
}
// What to save after a change: the places on screen, with the island of `heldItem` where it was let go.
function fix(layout, pieces, metrics, heldItem) {
    if (!pinned(layout)) return layout;
    const moved = {};
    for (const box of place(layout, pieces, metrics, heldItem).boxes) moved[box.index] = box.start;
    return pin(layout, pieces, metrics, moved);
}
const pinned = layout => layout.some(island => island.at !== null);

function move(layout, pieces, metrics, index, start) {
    return pin(layout, pieces, metrics, {[index]: start});
}

// Cuts an island right before a piece. Islands that stood on their own spot stay there; the new one starts at the cut.
function split(layout, pieces, metrics, before) {
    const index = layout.findIndex(island => island.items.includes(before));
    const at = layout[index]?.items.indexOf(before);
    if (!(at > 0)) return layout;
    const base = pinned(layout) ? pin(layout, pieces, metrics) : layout;
    const spots = place(base, pieces, metrics);
    const own = base.findIndex(island => island.items.includes(before));
    const items = base[own].items;
    const next = [...base.slice(0, own), {items: items.slice(0, at), at: base[own].at}, {items: items.slice(at), at: base[own].at}, ...base.slice(own + 1)];
    if (!pinned(layout)) return next;
    const start = spots.boxes.find(box => box.index === own).start;
    return pin(next, pieces, metrics, {[own]: start, [own + 1]: spots.starts[before] - metrics.pad + metrics.gap});
}

// Joins an island to the one before it that shows something, which keeps its place.
function join(layout, pieces, metrics, item) {
    const base = pinned(layout) ? pin(layout, pieces, metrics) : layout;
    const boxes = place(base, pieces, metrics).boxes;
    const at = boxes.findIndex(box => box.items.includes(item));
    if (at < 1) return layout;
    const into = boxes[at - 1], from = boxes[at];
    const next = base.map((island, index) => index === into.index ? {items: island.items.concat(base[from.index].items), at: island.at} : island);
    // The joined island keeps its start; `pin` needs its new index once the other is gone.
    next.splice(from.index, 1);
    return pinned(layout) ? pin(next, pieces, metrics, {[into.index > from.index ? into.index - 1 : into.index]: into.start}) : next;
}

// The islands after letting go of a piece with its middle at `middle`: inside the island there, or as one of its own
// where there is none within `reach`.
function drop(layout, pieces, metrics, id, middle, reach) {
    const sizes = sizesOf(pieces), size = sizes.get(id) ?? 0;
    const from = layout.findIndex(island => island.items.includes(id));
    const spots = place(layout, pieces, metrics);
    const away = box => Math.max(box.start - middle, middle - box.start - box.size, 0);
    const target = spots.boxes.filter(box => away(box) < reach && !(box.items.length === 1 && box.items[0] === id))
        .sort((a, b) => away(a) - away(b))[0];
    const alone = layout[from].items.filter(each => sizes.has(each)).length === 1;
    if (!target && alone) return move(layout, pieces, metrics, from, middle - size / 2 - metrics.pad);
    // Places on screen now, so what the piece leaves and what it joins stay put. A cluster in the middle stays one.
    const keep = {};
    spots.boxes.forEach(box => keep[box.index] = box.start);
    const next = layout.map(island => ({items: island.items.filter(each => each !== id), at: island.at}));
    if (target) {
        const others = next[target.index].items;
        // Pushed against an end of the dock, a wide piece still has its middle short of a narrow one there.
        const first = middle - size / 2 <= metrics.margin, last = middle + size / 2 >= metrics.length - metrics.margin;
        let index = others.length;
        for (const each of last ? [] : target.items)
            if (each !== id && (first || middle < spots.starts[each] + sizes.get(each) / 2)) {
                index = others.indexOf(each);
                break;
            }
        others.splice(index, 0, id);
    } else {
        next.push({items: [id], at: 0});
        keep[next.length - 1] = middle - size / 2 - metrics.pad;
    }
    const kept = next.map((island, index) => ({island, start: keep[index]})).filter(entry => entry.island.items.length);
    if (target && !pinned(layout)) return kept.map(entry => entry.island);
    const moved = {};
    kept.forEach((entry, index) => moved[index] = entry.start);
    return pin(kept.map(entry => ({items: entry.island.items, at: entry.island.at ?? 0})), pieces, metrics, moved);
}
