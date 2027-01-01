.pragma library

// Every dock but the Segments one is laid out as a bar: every piece (the apps, a widget, one of Omarchy's own) sits in one of three
// regions along the edge. A piece is { id, size, tight, home }: `tight` ones bring their own margins, and `home` is
// the region it has on Omarchy's bar.
const REGIONS = ["left", "center", "right"];

// Which pieces each region holds, in order. Without a saved layout each sits where the bar has it. A piece the layout
// does not know yet goes beside its neighbour, and one that is missing keeps its place for when it returns.
function regions(saved, pieces) {
    const out = {left: [], center: [], right: []};
    if (!REGIONS.some(region => Array.isArray(saved?.[region]))) {
        for (const piece of pieces) out[REGIONS.includes(piece.home) ? piece.home : "right"].push(piece.id);
        return out;
    }
    const placed = new Set();
    for (const region of REGIONS)
        for (const id of Array.isArray(saved?.[region]) ? saved[region] : [])
            if (typeof id === "string" && !placed.has(id)) {
                placed.add(id);
                out[region].push(id);
            }
    pieces.forEach((piece, index) => {
        if (placed.has(piece.id)) return;
        placed.add(piece.id);
        const before = index > 0 ? pieces[index - 1].id : "";
        const region = REGIONS.find(name => out[name].includes(before)) ?? "center";
        out[region].splice(out[region].indexOf(before) + 1, 0, piece.id);
    });
    return out;
}

// Where each piece starts along a dock this long. The center stays in the middle until a side reaches it.
function place(layout, pieces, length, margin, spacing) {
    const known = new Map(pieces.filter(piece => piece.size > 0).map(piece => [piece.id, piece]));
    const rows = {};
    for (const region of REGIONS) {
        const items = layout[region].map(id => known.get(id)).filter(Boolean);
        let size = 0;
        const starts = items.map((piece, index) => {
            if (index > 0) size += piece.tight && items[index - 1].tight ? 0 : spacing;
            const start = size;
            size += piece.size;
            return start;
        });
        rows[region] = {items, starts, size};
    }
    const from = rows.left.size ? margin + rows.left.size + spacing : margin;
    const to = length - margin - (rows.right.size ? rows.right.size + spacing : 0);
    const origin = {
        left: margin,
        center: Math.max(from, Math.min(to - rows.center.size, (length - rows.center.size) / 2)),
        right: length - margin - rows.right.size
    };
    const out = {};
    for (const region of REGIONS)
        rows[region].items.forEach((piece, index) => out[piece.id] = Math.round(origin[region] + rows[region].starts[index]));
    return out;
}

// The layout after letting go of a piece with its middle at `middle`: of all the places it could take, the one that
// would put it closest to there. `within` has the regions it may go to.
function drop(layout, pieces, id, middle, length, margin, spacing, within = REGIONS) {
    const size = pieces.find(piece => piece.id === id)?.size ?? 0;
    const known = new Set(pieces.filter(piece => piece.size > 0).map(piece => piece.id));
    // Prefer the saved order on ties, including slots separated only by hidden widgets.
    if (!known.has(id)) return layout;
    let best = layout;
    let distance = within.some(region => layout[region].includes(id))
        ? Math.abs(place(layout, pieces, length, margin, spacing)[id] + size / 2 - middle) : Infinity;
    const without = {};
    for (const name of REGIONS) without[name] = layout[name].filter(other => other !== id);
    for (const region of within) {
        for (let index = 0; index <= without[region].length; index++) {
            // Beside a piece that is not showing, the next place looks the same.
            if (index > 0 && !known.has(without[region][index - 1])) continue;
            const next = Object.assign({}, without, {[region]: [...without[region].slice(0, index), id, ...without[region].slice(index)]});
            const off = Math.abs(place(next, pieces, length, margin, spacing)[id] + size / 2 - middle);
            if (off < distance) {
                distance = off;
                best = next;
            }
        }
    }
    return best;
}
