.pragma library

// Omarchy's categories, gathered into a few sections: most have one or two widgets, too few for a heading each.
const SECTIONS = [
    {name: "Quick toggles", categories: ["Toggle"]},
    {name: "Connections", categories: ["Network"]},
    {name: "Sound and media", categories: ["Audio", "Media"]},
    {name: "System", categories: ["System", "Status", "Hardware", "Compositor"]}
];
const LAYOUT = ["left", "leftEnd", "centerBegin", "center", "centerEnd", "rightBegin", "right"];

// Omarchy keeps its toggles (do not disturb, night light, stay awake…) in one widget that shows the inactive ones
// only while the bar is hovered. Here each gets a card, from the widget itself limited to that one item.
const INDICATORS = "omarchy.indicators";
function toggles(entry, options) {
    const chosen = entry.settings.items?.length ? entry.settings.items : entry.settings.indicators?.length ? entry.settings.indicators : options.map(option => option.value);
    return Array.from(chosen).map(item => {
        const key = typeof item === "string" ? item : item?.id ?? "";
        const option = options.find(option => option.value === key) ?? {};
        return Object.assign({}, entry, {id: INDICATORS + "#" + key, toggle: key, category: "Toggle", name: option.label || key, description: option.description || "",
            settings: Object.assign({}, entry.settings, {items: [item], alwaysShow: true})});
    }).filter(each => each.toggle);
}
// The bar's widgets in the bar's order: [{ id, widget, settings, name, description, category, toggle? }].
function entries(layout, widgets, covered, workspaces) {
    const sections = LAYOUT.filter(key => key in layout).concat(Object.keys(layout).filter(key => !LAYOUT.includes(key)));
    const out = [];
    for (const section of sections) {
        for (const entry of layout[section] || []) {
            const id = typeof entry === "string" ? entry : entry?.id;
            if (!id || covered.includes(id) || !workspaces && /workspaces$/.test(id) || !widgets?.[id])
                continue;
            const meta = widgets[id].metadata || {};
            const made = {id, widget: id, region: /^left/.test(section) ? "left" : /^center/.test(section) ? "center" : "right", settings: typeof entry === "string" ? {} : entry, name: meta.displayName || meta.name || id,
                description: meta.description || "", category: meta.category || "Other"};
            const options = id === INDICATORS ? meta.schema?.find?.(field => field.key === "items")?.options : null;
            if (options?.length)
                out.push(...toggles(made, options));
            else
                out.push(made);
        }
    }
    return out;
}
// What the Slim dock shows in place of the bar: the same widgets in the same order, without those the dock has
// itself. A toggle only shows while it is on, as on the bar.
function inline(layout, widgets, covered, hidden) {
    const seen = {};
    return entries(layout, widgets, covered.concat("omarchy.menu", "omarchy.spacer"), true).filter(entry => !hidden.includes(entry.id)).map(entry => {
        const settings = entry.toggle ? Object.assign({}, entry.settings, {alwaysShow: false}) : entry.settings;
        // Tells a widget that stays from one to build again, which a change of its settings asks for.
        const key = entry.id + JSON.stringify(settings);
        seen[key] = (seen[key] ?? 0) + 1;
        return Object.assign({}, entry, {settings, key: key + "#" + seen[key]});
    });
}
// The widgets chosen for the dock in the other layouts, in the order they were chosen. Chosen, a toggle is there to be
// pressed, so it shows whether it is on or not.
function chosen(entries, ids) {
    return ids.map(id => entries.find(entry => entry.id === id)).filter(Boolean)
        .map(entry => Object.assign({}, entry, {key: "dock:" + entry.id + JSON.stringify(entry.settings)}));
}
// Pinned widgets first, in the order they were pinned; then the sections; then whatever fits none of them.
function sections(entries, pinned) {
    const rest = entries.filter(entry => !pinned.includes(entry.id));
    const known = SECTIONS.reduce((all, section) => all.concat(section.categories), []);
    const out = [{name: "Pinned", entries: pinned.map(id => entries.find(entry => entry.id === id)).filter(Boolean)}];
    for (const section of SECTIONS)
        out.push({name: section.name, entries: rest.filter(entry => section.categories.includes(entry.category))});
    out.push({name: "More", entries: rest.filter(entry => !known.includes(entry.category))});
    return out.filter(section => section.entries.length);
}
function matches(entry, detail, query) {
    const text = [entry.name, entry.category, entry.id, entry.description, detail].join(" ").toLowerCase();
    return query.trim().toLowerCase().split(/\s+/).every(word => text.includes(word));
}
// "Mouse · Battery 82%" under the title "Mouse" says it twice; "Microphone is live" is a sentence and stays.
function withoutName(line, name) {
    const rest = line.toLowerCase().startsWith(name.toLowerCase()) ? line.slice(name.length) : "";
    return /^\s*[·:,–—-]\s*\S/.test(rest) ? rest.replace(/^\s*[·:,–—-]\s*/, "") : line;
}
// What a widget says about itself right now: the tooltips it would show on the bar, on one line.
function live(tips, name) {
    const lines = tips.map(tip => String(tip || "").split("\n").map(line => line.trim()).filter(Boolean).join(" · "))
        .map(line => withoutName(line, name));
    return lines.filter((line, index) => line && line !== name && lines.indexOf(line) === index).join(", ");
}
// A toggle's tooltip names what a click would do, so its card says how things are instead.
function state(entry, active, tip) {
    if (entry.toggle === "Reminder")
        return String(tip || "").split("\n")[0] || "None set";
    return active ? "On" : "Off";
}
function toggled(list, id) {
    return list.includes(id) ? list.filter(each => each !== id) : list.concat([id]);
}
// How many columns a card needs to show a widget this wide beside its name.
function span(widgetWidth, columnWidth, gap, columns) {
    return Math.max(1, Math.min(columns, Math.ceil((widgetWidth + 112 + gap) / (columnWidth + gap))));
}
// The card an arrow key leads to from `from`, given every card's { x, y, width, height }; -1 when there is none.
function step(rects, from, dx, dy) {
    const at = rects[from];
    if (!at)
        return rects.length ? 0 : -1;
    if (dx)
        return from + dx >= 0 && from + dx < rects.length ? from + dx : -1;
    const middle = rect => rect.x + rect.width / 2;
    let best = -1, distance = Infinity;
    rects.forEach((rect, index) => {
        const down = (rect.y - at.y) * dy;
        if (down <= 1)
            return;
        // The nearest row first, then the nearest card on it.
        const far = down * 1000 + Math.abs(middle(rect) - middle(at));
        if (far < distance) {
            distance = far;
            best = index;
        }
    });
    return best;
}
