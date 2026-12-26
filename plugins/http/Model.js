.pragma library

// The workspace document: { id, name, icon, color, baseUrl, variables, headers, auth, settings, environments, environment, items, tabs, tab, closed }.
// items is a flat list of folders and requests; order in the list is order on screen, and parent names the folder.
const METHODS = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS", "TRACE", "CONNECT"];
const SENSITIVE = /authorization|cookie|token|secret|passw|api[-_]?key|credential|session|signature|private[-_]?key/i;
const COLORS = ["#4fb0c6", "#6aa7f8", "#a78bfa", "#e879a6", "#f07167", "#f2a65a", "#e3c14f", "#6cc48a"];
const ICONS = ["globe", "terminal", "folder", "flag", "health", "clock", "pinned", "comment"];

function uid(size = 16) {
    let id = "";
    while (id.length < size)
        id += Math.floor(Math.random() * 16).toString(16);
    return id;
}
function clone(value) { return JSON.parse(JSON.stringify(value)); }
function without(value, keys) {
    const out = Object.assign({}, value);
    for (const key of keys) delete out[key];
    return out;
}
function isRef(value) { return typeof value === "string" && value.startsWith("@secret:"); }
function hasTemplate(value) { return /\{\{/.test(value ?? ""); }
function isSensitive(row) { return !!row.secret || SENSITIVE.test(row.name ?? ""); }
function refsIn(value) { return (JSON.stringify(value) ?? "").match(/@secret:[0-9a-f]{32}/g)?.map(ref => ref.slice(8)) ?? []; }

function environment(name, more) {
    return Object.assign({id: uid(), name, color: "", baseUrl: "", variables: [], headers: [], auth: {type: "inherit"}, settings: {}, guard: false}, more);
}
function request(more) {
    return Object.assign({id: uid(), type: "request", name: "", parent: "", kind: "http", method: "GET", url: "", params: [], pathParams: [], headers: [],
        auth: {type: "inherit"}, body: {type: "none", text: "", fields: [], file: "", variables: ""}, settings: {}, assertions: [], extract: [], pre: "", post: "", scripts: false}, more);
}
function folder(name, parent = "") {
    return {id: uid(), type: "folder", name, parent, open: true, baseUrl: "", variables: [], headers: [], auth: {type: "inherit"}, settings: {}};
}
function workspace(name, more) {
    const environments = [environment("Local", {color: "#6cc48a"}), environment("Development", {color: "#6aa7f8"}), environment("Homologation", {color: "#e3c14f"}),
        environment("Production", {color: "#f07167", guard: true})];
    const first = request({draft: true});
    return Object.assign({version: 1, id: uid(), name, icon: "globe", color: COLORS[0], baseUrl: "", variables: [], headers: [], auth: {type: "none"}, settings: {},
        environments, environment: environments[0].id, items: [first], tabs: [first.id], tab: first.id}, more);
}
// Fill what an older file, an import or a hand edit left out, so the interface can rely on every field.
function normalizeItem(item) {
    const base = item.type === "folder" ? folder(item.name ?? "Untitled") : request({});
    const out = Object.assign(base, item);
    for (const key of ["variables", "headers", "params", "pathParams", "assertions", "extract"])
        if (key in base && !Array.isArray(out[key])) out[key] = [];
    if (out.type === "request") {
        out.body = Object.assign({type: "none", text: "", fields: [], file: "", variables: ""}, out.body);
        out.method = String(out.method || "GET").toUpperCase();
    }
    out.auth = out.auth?.type ? out.auth : {type: "inherit"};
    out.settings = out.settings ?? {};
    return out;
}
function normalize(doc) {
    const out = Object.assign(workspace(doc.name || "Workspace"), doc);
    out.items = (Array.isArray(doc.items) ? doc.items : []).filter(item => item?.id).map(normalizeItem);
    out.environments = (Array.isArray(doc.environments) ? doc.environments : []).filter(row => row?.id).map(row => Object.assign(environment(row.name || "Environment"), row));
    const ids = new Set(out.items.map(item => item.id));
    for (const item of out.items)
        if (item.parent && (!ids.has(item.parent) || within(out, item.id, item.parent))) item.parent = "";
    out.tabs = (Array.isArray(doc.tabs) ? doc.tabs : []).filter(id => tabExists(out, id));
    // Unsaved requests live only as tabs.
    out.items = out.items.filter(item => !item.draft || out.tabs.includes(item.id));
    if (!out.tabs.length) {
        const fresh = request({draft: true});
        out.items.push(fresh);
        out.tabs = [fresh.id];
    }
    if (!out.tabs.includes(out.tab)) out.tab = out.tabs[0];
    if (out.environment && !out.environments.some(row => row.id === out.environment)) out.environment = "";
    return out;
}
function find(doc, id) { return doc?.items.find(item => item.id === id) ?? null; }
// Tabs hold a request id, "workspace", "env:<id>", "folder:<id>" or "run:<id>".
function tabExists(doc, tab) {
    const [kind, id] = String(tab).includes(":") ? tab.split(":") : [tab === "workspace" ? tab : "request", tab];
    if (kind === "workspace") return true;
    if (kind === "env") return doc.environments.some(row => row.id === id);
    if (kind === "folder" || kind === "run") return find(doc, id)?.type === "folder" || kind === "run" && id === "all";
    return find(doc, id)?.type === "request";
}
// The folders above an item, outermost first.
function chain(doc, item) {
    const out = [], seen = new Set();
    let at = item?.parent;
    while (at && !seen.has(at)) {
        seen.add(at);
        const node = find(doc, at);
        if (!node) break;
        out.unshift(node);
        at = node.parent;
    }
    return out;
}
function within(doc, ancestor, id) {
    return ancestor === id || chain(doc, find(doc, id)).some(node => node.id === ancestor);
}
function branch(doc, id) {
    const ids = new Set([id]);
    let grew = true;
    while (grew) {
        grew = false;
        for (const item of doc.items)
            if (item.parent && ids.has(item.parent) && !ids.has(item.id)) { ids.add(item.id); grew = true; }
    }
    return doc.items.filter(item => ids.has(item.id));
}
function byParent(doc) {
    const children = {};
    for (const item of doc.items)
        if (!item.draft) (children[item.parent] = children[item.parent] || []).push(item);
    return children;
}
// The requests under a folder ("" or "all" for everything), in the order they appear.
function sequence(doc, id) {
    const children = byParent(doc), out = [];
    const visit = parent => { for (const item of children[parent] || []) item.type === "folder" ? visit(item.id) : out.push(item); };
    visit(id === "all" ? "" : id);
    return out;
}
function label(item) { return item?.name || (item?.url || "").replace(/^\w+:\/\//, "") || (item?.type === "folder" ? "Untitled" : "New request"); }
function badge(item) { return item?.kind === "graphql" ? "GQL" : item?.kind === "ws" ? "WS" : item?.kind === "sse" ? "SSE" : ({DELETE: "DEL", OPTIONS: "OPT", CONNECT: "CON"})[item?.method] ?? item?.method ?? "GET"; }
// Rows for the sidebar. A search ignores folding and matches name, method and endpoint.
function tree(doc, query = "", favorites = false) {
    if (!doc) return [];
    const words = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const row = (item, depth) => ({id: item.id, type: item.type, name: label(item), badge: item.type === "request" ? badge(item) : "", method: item.method ?? "", kind: item.kind ?? "",
        depth, open: item.open !== false, favorite: !!item.favorite, url: item.url ?? ""});
    if (words.length || favorites)
        return sequence(doc, "all").filter(item => (!favorites || item.favorite) && words.every(word => [item.name, item.method, item.kind, item.url].join(" ").toLowerCase().includes(word))).map(item => row(item, 0));
    const children = byParent(doc), out = [];
    const visit = (parent, depth) => {
        for (const item of children[parent] || []) {
            out.push(row(item, depth));
            if (item.type === "folder" && item.open !== false) visit(item.id, depth + 1);
        }
    };
    visit("", 0);
    return out;
}
// place: "before", "after" or "inside" the target. Returns false for a move that makes no sense.
function move(doc, id, target, place) {
    const item = find(doc, id), other = find(doc, target);
    if (!item || !other || id === target || item.type === "folder" && within(doc, id, target)) return false;
    if (place === "inside" && other.type !== "folder") return false;
    doc.items.splice(doc.items.indexOf(item), 1);
    if (place === "inside") {
        item.parent = target;
        other.open = true;
        doc.items.push(item);
    } else {
        item.parent = other.parent;
        doc.items.splice(doc.items.indexOf(other) + (place === "after" ? 1 : 0), 0, item);
    }
    return true;
}
// Copies get new ids, and their own slot for an OAuth token.
function renew(items) {
    const ids = {};
    const copies = clone(items);
    for (const item of copies) ids[item.id] = uid();
    for (const item of copies) {
        item.id = ids[item.id];
        item.parent = ids[item.parent] ?? item.parent;
        if (item.auth?.tokenRef) item.auth.tokenRef = "@secret:" + uid(32);
    }
    return copies;
}
function duplicate(doc, id) {
    const source = find(doc, id);
    if (!source) return "";
    const nodes = branch(doc, id);
    const copies = renew(nodes);
    const top = copies[nodes.indexOf(source)];
    top.name = label(source) + " copy";
    const last = Math.max(...nodes.map(node => doc.items.indexOf(node)));
    doc.items.splice(last + 1, 0, ...copies);
    return top.id;
}
function duplicateWorkspace(doc) {
    const copy = clone(doc);
    copy.id = uid();
    copy.name = doc.name + " copy";
    copy.items = renew(copy.items.filter(item => !item.draft));
    for (const level of [copy, ...copy.environments])
        if (level.auth?.tokenRef) level.auth.tokenRef = "@secret:" + uid(32);
    copy.tabs = [];
    return normalize(copy);
}
function setVariable(level, name, value, secret) {
    level.variables = level.variables ?? [];
    const row = level.variables.find(row => row.name === name);
    if (value === null)
        level.variables = level.variables.filter(row => row.name !== name);
    else if (row)
        Object.assign(row, {value, secret: !!secret, enabled: true});
    else
        level.variables.push({name, value, secret: !!secret, enabled: true});
}
// Every variable a request can use, nearest level last wins: [{ name, value, from }].
function variables(doc, item) {
    const env = doc?.environments.find(row => row.id === doc.environment);
    const found = {};
    for (const level of [doc, env, ...(item ? chain(doc, item) : [])]) {
        if (!level) continue;
        if (level.baseUrl) found.baseUrl = {name: "baseUrl", value: level.baseUrl, from: level.name};
        for (const row of level.variables ?? [])
            if (row.enabled !== false && row.name)
                found[row.name] = {name: row.name, value: isRef(row.value) || isSensitive(row) ? "••••••" : row.value, from: level.name};
    }
    return Object.values(found).sort((a, b) => a.name.localeCompare(b.name))
        .concat(["$guid", "$timestamp", "$isoTimestamp", "$randomInt"].map(name => ({name, value: "", from: "generated"})));
}
// Path parameters follow the URL: /users/:id and /users/{id}.
function pathNames(url) {
    const path = String(url ?? "").replace(/\{\{[^}]*\}\}/g, "").replace(/^\w+:\/\/[^/]*/, "").split(/[?#]/)[0];
    const names = (path.match(/\/(?::[A-Za-z_][\w-]*|\{[\w-]+\})(?=\/|$|\.)/g) ?? []).map(part => part.replace(/[\/:{}]/g, ""));
    return [...new Set(names)];
}
function syncPath(item) {
    const names = pathNames(item.url), held = item.pathParams ?? [];
    if (names.join() === held.map(row => row.name).join()) return false;
    item.pathParams = names.map(name => held.find(row => row.name === name) ?? {name, value: "", enabled: true});
    return true;
}
function isWrite(item) {
    return item.kind === "graphql" ? /mutation/.test(item.body?.text ?? "") : !["ws", "sse"].includes(item.kind) && ["POST", "PUT", "PATCH", "DELETE", "CONNECT"].includes(item.method);
}
function size(bytes) {
    return bytes < 1024 ? Math.round(bytes) + " B" : bytes < 1048576 ? (bytes / 1024).toFixed(bytes < 10240 ? 1 : 0) + " KB" : (bytes / 1048576).toFixed(1) + " MB";
}
function duration(ms) { return ms < 1000 ? Math.round(ms) + " ms" : ms < 60000 ? (ms / 1000).toFixed(2) + " s" : Math.floor(ms / 60000) + "m " + Math.round(ms % 60000 / 1000) + "s"; }
