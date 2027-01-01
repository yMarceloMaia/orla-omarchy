.pragma library

// Settings one monitor can have of its own. Everything else, such as pins, folders and colors, is the same everywhere.
const OWN = ["dockLayout", "position", "size", "auto", "fillEdge", "dockExtraThickness", "dockFinish", "dockRounding", "dockDepth", "tileFill",
    "glass", "glassTransparency", "slimIndicatorStyle", "slimLayout", "segmentLayout", "edgeLayout", "rowLayout", "zoom", "fileTray", "mediaPlayer", "githubWidget", "usageWidget"];
function canDiffer(key) {
    return OWN.includes(key) || /^plugin\.[a-z0-9.-]+\.enabled$/.test(key);
}
function own(cfg, monitor) {
    const all = cfg.monitors;
    const mine = monitor && all && typeof all === "object" ? all[monitor] : null;
    return mine && typeof mine === "object" && !Array.isArray(mine) ? mine : {};
}
function customized(cfg, monitor) {
    return Object.keys(own(cfg, monitor)).some(canDiffer);
}
// What a monitor goes by: its own settings over the shared ones.
function merged(cfg, monitor) {
    const mine = own(cfg, monitor), out = Object.assign({}, cfg);
    for (const key of Object.keys(mine)) if (canDiffer(key)) out[key] = mine[key];
    return out;
}
// Whether something is on for any monitor, which is when its service has to run.
function anywhere(cfg, key, fallback) {
    return (cfg[key] ?? fallback) || Object.keys(cfg.monitors ?? {}).some(monitor => own(cfg, monitor)[key] === true);
}
// The `monitors` setting once one of them has nothing of its own anymore.
function shared(cfg, monitor) {
    const out = Object.assign({}, cfg.monitors);
    delete out[monitor];
    return out;
}
// The `monitors` setting after one monitor changed. Without a value the monitor goes back to sharing that one.
function changed(cfg, monitor, key, value) {
    const mine = Object.assign({}, own(cfg, monitor), {[key]: value});
    if (value === undefined) delete mine[key];
    const out = Object.assign({}, cfg.monitors, {[monitor]: mine});
    if (!Object.keys(mine).length) delete out[monitor];
    return out;
}
