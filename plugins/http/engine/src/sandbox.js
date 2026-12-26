// The world a request script sees. It runs in its own QuickJS process without files, network or the desktop session.
"use strict";
const __out = {sets: [], tests: [], logs: [], request: null, error: ""};
const __show = value => typeof value === "string" ? value : JSON.stringify(value) ?? String(value);
const console = {};
for (const level of ["log", "info", "warn", "error", "debug"])
    console[level] = (...values) => { if (__out.logs.length < 200) __out.logs.push({level, text: values.map(__show).join(" ").slice(0, 4000)}); };
function __scope(name, values) {
    return {
        get: key => values[key], has: key => key in values, toObject: () => ({...values}),
        set(key, value) { values[key] = __show(value); __all[key] = values[key]; __out.sets.push({scope: name, name: String(key), value: values[key]}); },
        unset(key) { delete values[key]; delete __all[key]; __out.sets.push({scope: name, name: String(key), value: null}); },
        replaceIn: text => String(text).replace(/\{\{\s*([\w.-]+)\s*\}\}/g, (all, key) => key in __all ? __all[key] : all)
    };
}
const __all = {...__in.variables};
const __same = (a, b) => {
    if (Object.is(a, b)) return true;
    if (typeof a !== "object" || typeof b !== "object" || !a || !b || Array.isArray(a) !== Array.isArray(b)) return false;
    const keys = Object.keys(a);
    return keys.length === Object.keys(b).length && keys.every(key => key in b && __same(a[key], b[key]));
};
function expect(actual, note) {
    let negate = false, deep = false;
    const check = (ok, words) => {
        const wrong = negate ? ok : !ok;
        negate = false;
        if (wrong) throw new Error((note ? note + ": " : "") + "expected " + __show(actual)?.slice(0, 200) + " " + words);
        return chain;
    };
    const kind = value => value === null ? "null" : Array.isArray(value) ? "array" : typeof value;
    const size = value => value?.length ?? Object.keys(value ?? {}).length;
    const chain = {
        equal: value => check(deep ? __same(actual, value) : actual === value, "to equal " + __show(value)),
        eql: value => check(__same(actual, value), "to equal " + __show(value)),
        a: name => check(kind(actual) === String(name).toLowerCase(), "to be a " + name),
        include: value => check(typeof actual === "string" || Array.isArray(actual) ? actual.includes(value)
            : Object.entries(value ?? {}).every(([key, item]) => __same(actual?.[key], item)), "to include " + __show(value)),
        property(name, ...value) {
            check(actual != null && Object(actual)[name] !== undefined && (!value.length || __same(actual[name], value[0])), "to have property " + name);
            return chain;
        },
        keys: (...names) => check(names.flat().every(name => name in Object(actual)), "to have keys " + names.flat().join(", ")),
        lengthOf: count => check(size(actual) === count, "to have length " + count),
        match: pattern => check(pattern.test(actual), "to match " + pattern),
        above: value => check(actual > value, "to be above " + value), below: value => check(actual < value, "to be below " + value),
        least: value => check(actual >= value, "to be at least " + value), most: value => check(actual <= value, "to be at most " + value),
        within: (low, high) => check(actual >= low && actual <= high, `to be within ${low}..${high}`),
        oneOf: values => check(values.includes(actual), "to be one of " + __show(values)),
        status: code => check(actual?.code === code || actual?.status === code, "to have status " + code),
        header: (name, ...value) => check(actual?.headers?.has(name) && (!value.length || actual.headers.get(name) === value[0]), "to have header " + name)
    };
    Object.assign(chain, {equals: chain.equal, eq: chain.equal, an: chain.a, contain: chain.include, includes: chain.include, contains: chain.include,
        greaterThan: chain.above, gt: chain.above, lessThan: chain.below, lt: chain.below, gte: chain.least, lte: chain.most, length: chain.lengthOf});
    for (const word of ["to", "be", "been", "is", "that", "which", "and", "has", "have", "with", "at", "of", "same"])
        Object.defineProperty(chain, word, {get: () => chain});
    const flags = {not: () => { negate = !negate; }, deep: () => { deep = true; }, ok: () => check(!!actual, "to be truthy"), true: () => check(actual === true, "to be true"),
        false: () => check(actual === false, "to be false"), null: () => check(actual === null, "to be null"), undefined: () => check(actual === undefined, "to be undefined"),
        exist: () => check(actual != null, "to exist"), empty: () => check(!size(actual), "to be empty"),
        success: () => check(actual?.code >= 200 && actual?.code < 300, "to be successful"), json: () => { actual?.json(); return chain; }};
    for (const [name, run] of Object.entries(flags))
        Object.defineProperty(chain, name, {get: () => { run(); return chain; }});
    return chain;
}
function __headers(list) {
    const find = name => list.findIndex(pair => pair[0].toLowerCase() === String(name).toLowerCase());
    const api = {
        get: name => list[find(name)]?.[1], has: name => find(name) >= 0, all: () => list.map(([key, value]) => ({key, value})),
        toObject: () => Object.fromEntries(list),
        remove(name) { const at = find(name); if (at >= 0) list.splice(at, 1); __out.sets.push({header: String(name), value: null}); },
        upsert(item, value) { const [name, text] = typeof item === "object" ? [item.key, item.value] : [item, value]; const at = find(name);
            if (at >= 0) list[at][1] = __show(text); else list.push([String(name), __show(text)]); __out.sets.push({header: String(name), value: __show(text)}); }
    };
    api.add = api.set = api.upsert;
    return api;
}
const pm = {
    info: {eventName: __in.phase, requestName: __in.request.name},
    environment: __scope("environment", __in.scopes.environment), collectionVariables: __scope("collection", __in.scopes.collection),
    globals: __scope("workspace", __in.scopes.workspace), variables: __scope("local", __all),
    request: {method: __in.request.method, url: __in.request.url, body: __in.request.body, headers: __headers(__in.request.headers)},
    test(name, run) {
        try { run(); __out.tests.push({name: String(name), ok: true, detail: ""}); }
        catch (error) { __out.tests.push({name: String(name), ok: false, detail: String(error?.message ?? error)}); }
    },
    expect, sendRequest() { throw new Error("Scripts have no network access."); }
};
pm.workspace = pm.globals;
if (__in.response) {
    const r = __in.response;
    pm.response = {code: r.status, status: r.reason, responseTime: r.time, responseSize: r.size, headers: __headers(r.headers), text: () => r.text ?? "", json: () => JSON.parse(r.text)};
    Object.defineProperty(pm.response, "to", {get: () => expect(pm.response).to});
}
try {
    new Function("pm", "console", "expect", "orla", "insomnia", __in.code)(pm, console, expect, pm, pm);
} catch (error) {
    __out.error = (error?.name ?? "Error") + ": " + (error?.message ?? error);
}
__out.request = {method: String(pm.request.method), url: String(pm.request.url), body: pm.request.body == null ? null : __show(pm.request.body)};
print("\n" + __in.marker + JSON.stringify(__out));
