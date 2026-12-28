.pragma library

// How many notifications each app on the dock has waiting, read from what Omarchy's notification service keeps.

function parse(text) {
    try {
        const rows = JSON.parse(text);
        return Array.isArray(rows) ? rows.filter(row => row && typeof row === "object" && typeof row.key === "string" && Number.isFinite(row.ts)) : [];
    } catch (_) {
        return [];
    }
}
function lower(value) {
    return typeof value === "string" ? value.trim().toLowerCase() : "";
}
// The app on the dock a notification came from. A site's own app goes before the browser that ran it.
function owner(row, apps) {
    const site = lower(row.source).replace(/^www\./, "");
    if (/^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(site)) {
        const app = apps.find(app => (lower(app.key) + " " + lower(app.command)).split(/[^a-z0-9.-]+|__|-(?=chrome|default)/).some(word => word.replace(/^(chrome-|www\.)+/, "") === site));
        if (app) return app.key;
    }
    const names = [row.app, row.appIcon].map(lower).filter(Boolean);
    return apps.find(app => names.some(name => [app.key, app.name, app.icon].some(own => lower(own).replace(/\.desktop$/, "") === name)))?.key ?? "";
}
// rows: the closed ones first, since a notification can be in both files for a moment.
// apps: [{key, name, icon, command}]; seen: when each app last had the focus; since: when counting began.
function count(rows, apps, seen, since) {
    const out = {}, known = new Set();
    for (const row of rows) {
        if (known.has(row.key)) continue;
        known.add(row.key);
        if (row.closed_reason === "dismissed" || row.closed_reason === "activated") continue;
        const key = owner(row, apps);
        if (key && row.ts > Math.max(since, seen[key] ?? 0)) out[key] = (out[key] ?? 0) + 1;
    }
    return out;
}
