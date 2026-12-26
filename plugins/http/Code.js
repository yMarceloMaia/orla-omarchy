.pragma library

// Formatting and highlighting. JSON is handled as tokens, never parsed and rewritten: large numbers, key order,
// repeated keys and {{variables}} all survive.
const TOKEN = /\{\{\s*[$\w.-]+\s*\}\}|"[^"\\]*(?:\\[\s\S][^"\\]*)*"|[{}\[\],:]|[^\s{}\[\],:"]+|"/g;

// An incremental JSON reader: call step() until it returns true, so a long body never blocks the dock.
function reader(text) {
    return {text, regex: new RegExp(TOKEN.source, "g"), lines: [], stack: [], key: null, line: null, done: false};
}
function step(state, budget) {
    const {regex, text, lines, stack} = state;
    const begin = () => {
        if (state.line) return state.line;
        const top = stack[stack.length - 1];
        const line = {depth: stack.length, key: state.key, value: "", open: "", end: -1, comma: false, parent: top ? top.index : -1, at: top ? top.count++ : 0};
        state.key = null;
        lines.push(line);
        return line;
    };
    while (budget-- > 0) {
        const match = regex.exec(text);
        if (!match) {
            state.done = true;
            return true;
        }
        const token = match[0];
        const top = stack[stack.length - 1];
        if (token === "{" || token === "[") {
            const line = begin();
            line.open = token;
            stack.push({index: lines.length - 1, count: 0, array: token === "["});
            state.line = null;
        } else if (token === "}" || token === "]") {
            const opened = stack.pop();
            if (opened && opened.count === 0) {
                lines[opened.index].value = lines[opened.index].open + token;
                lines[opened.index].open = "";
                state.line = lines[opened.index];
            } else {
                lines.push({depth: stack.length, key: null, value: token, open: "", end: -1, comma: false, parent: opened ? opened.index : -1, at: -1, closing: true});
                if (opened) lines[opened.index].end = lines.length - 1;
                state.line = lines[lines.length - 1];
            }
        } else if (token === ",") {
            if (state.line) state.line.comma = true;
            state.line = null;
        } else if (token === ":" && top && !top.array && state.line && state.line.key === null && state.line.value) {
            state.line.key = state.line.value;
            state.line.value = "";
            state.pendingLine = state.line;
            state.line = null;
            // Reopen the same line for the value that follows.
            const line = state.pendingLine;
            const next = regex.exec(text);
            if (!next) { state.done = true; return true; }
            if (next[0] === "{" || next[0] === "[") {
                line.open = next[0];
                stack.push({index: lines.length - 1, count: 0, array: next[0] === "["});
            } else {
                line.value = next[0];
                state.line = line;
            }
        } else {
            const line = begin();
            line.value += (line.value ? " " : "") + token;
            state.line = line;
        }
    }
    return false;
}
function jsonLines(text) {
    const state = reader(text);
    while (!step(state, 100000)) {}
    return state.lines;
}
function lineText(line, clip = 0) {
    const value = clip && line.value.length > clip ? line.value.slice(0, clip) + "…" : line.value;
    return (line.key !== null ? line.key + ": " : "") + value + line.open + (line.comma ? "," : "");
}
function formatJson(text) {
    return jsonLines(text).map(line => "  ".repeat(line.depth) + lineText(line)).join("\n");
}
// Path of a line for assertions and extraction: data.items[0].id
function pathOf(lines, index) {
    const parts = [];
    for (let at = lines[index].closing ? lines[index].parent : index; at >= 0 && lines[at].parent >= 0; at = lines[at].parent) {
        const line = lines[at];
        if (line.key === null) {
            parts.unshift("[" + line.at + "]");
            continue;
        }
        let key = line.key;
        try { key = JSON.parse(key); } catch (_) {}
        parts.unshift(/^[^.\[\]"'\s]+$/.test(key) ? "." + key : "[" + JSON.stringify(key).replace(/\\"/g, '"') + "]");
    }
    return parts.join("").replace(/^\./, "");
}
function plainValue(lines, index) {
    const line = lines[index];
    if (line.open) {
        const until = line.end < 0 ? lines.length - 1 : line.end;
        const out = [line.open];
        for (let at = index + 1; at <= until; at++)
            out.push("  ".repeat(lines[at].depth - line.depth) + lineText(lines[at]));
        return out.join("\n").replace(/,$/, "");
    }
    try {
        const value = JSON.parse(line.value);
        if (typeof value === "string") return value;
    } catch (_) {}
    return line.value;
}
// Which lines show, given the folded ones: a list of indexes.
function visible(lines, folded) {
    const out = [];
    for (let at = 0; at < lines.length; at++) {
        out.push(at);
        if (folded[at] && lines[at].end > at) at = lines[at].end;
    }
    return out;
}
// "" when valid. Variables outside strings stand for any value.
function checkJson(text) {
    if (!text.trim()) return "";
    const probe = text.replace(/"(?:[^"\\]|\\.)*"|\{\{\s*[$\w.-]+\s*\}\}/g, part => part[0] === "{" ? "0".padEnd(part.length, " ") : part);
    try {
        JSON.parse(probe);
        return "";
    } catch (error) {
        // Qt reports no position, so find where the structure breaks.
        return "Invalid JSON" + locate(probe);
    }
}
function locate(text) {
    const regex = /\s+|"(?:[^"\\\n]|\\.)*"|-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?(?![\w.])|true\b|false\b|null\b|[{}\[\],:]/g;
    const stack = [];
    let state = "value", at = 0;
    const fail = () => {
        const before = text.slice(0, at).split("\n");
        return " at line " + before.length + ", column " + (before[before.length - 1].length + 1);
    };
    while (at < text.length) {
        regex.lastIndex = at;
        const match = regex.exec(text);
        if (!match || match.index !== at) return fail();
        const token = match[0], top = stack[stack.length - 1];
        if (!/^\s/.test(token)) {
            if (token === "{" || token === "[") {
                if (!["value", "first"].includes(state) || state === "first" && top !== "[") return fail();
                stack.push(token);
                state = "first";
            } else if (token === "}" || token === "]") {
                if (!stack.length || (token === "}") !== (top === "{") || !["first", "next"].includes(state)) return fail();
                stack.pop();
                state = "next";
            } else if (token === ",") {
                if (state !== "next" || !stack.length) return fail();
                state = top === "{" ? "key" : "value";
            } else if (token === ":") {
                if (state !== "colon") return fail();
                state = "value";
            } else if (state === "key" || state === "first" && top === "{") {
                if (token[0] !== '"') return fail();
                state = "colon";
            } else if (state === "value" || state === "first") {
                state = "next";
            } else {
                return fail();
            }
        }
        at += token.length;
    }
    return " at the end";
}
const VOID = /^<(?:area|base|br|col|embed|hr|img|input|link|meta|source|track|wbr)\b/i;
function formatXml(text) {
    const tokens = text.match(/<!--[\s\S]*?-->|<!\[CDATA\[[\s\S]*?\]\]>|<(script|style|pre|textarea)\b[\s\S]*?<\/\1\s*>|<[^>]*>|[^<]+/gi) ?? [];
    const out = [];
    let depth = 0;
    for (let at = 0; at < tokens.length; at++) {
        const token = tokens[at].trim();
        if (!token) continue;
        const pad = () => "  ".repeat(Math.max(0, depth));
        if (/^<\//.test(token)) {
            depth--;
            out.push(pad() + token);
        } else if (/^<[^!?]/.test(token) && !/\/>$/.test(token) && !VOID.test(token) && !/^<(script|style|pre|textarea)\b[\s\S]*<\//i.test(token)) {
            const inner = tokens[at + 1], close = tokens[at + 2];
            if (inner && /^<\//.test(inner)) {
                out.push(pad() + token + inner.trim());
                at++;
            } else if (inner && inner[0] !== "<" && close && /^<\//.test(close) && inner.length < 200) {
                out.push(pad() + token + inner.trim() + close.trim());
                at += 2;
            } else {
                out.push(pad() + token);
                depth++;
            }
        } else {
            out.push(pad() + token);
        }
    }
    return out.join("\n");
}
function language(mime, text) {
    if (/json/.test(mime)) return "json";
    if (/html/.test(mime)) return "html";
    if (/xml/.test(mime)) return "xml";
    if (/javascript/.test(mime)) return "script";
    const start = (text ?? "").slice(0, 200).replace(/^\s+/, "");
    return /^[\[{]/.test(start) ? "json" : /^<\?xml/.test(start) ? "xml" : /^<(!doctype html|html)/i.test(start) ? "html" : "text";
}
function format(text, lang) { return lang === "json" ? formatJson(text) : lang === "xml" || lang === "html" ? formatXml(text) : text; }

function escape(text) {
    return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/\t/g, "    ").replace(/ /g, "&nbsp;");
}
const RULES = {
    json: [[/\{\{[^}]*\}\}/, "variable"], [/"(?:[^"\\]|\\.)*"(?=\s*:)/, "key"], [/"(?:[^"\\]|\\.)*"?/, "string"], [/-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b/, "number"], [/\b(?:true|false|null)\b/, "word"]],
    xml: [[/\{\{[^}]*\}\}/, "variable"], [/<!--.*?(?:-->|$)/, "comment"], [/<\/?[\w:.-]+|\/?>|<[!?][\w-]*/, "key"], [/[\w:.-]+(?==["'])/, "word"], [/"[^"]*"|'[^']*'/, "string"]],
    graphql: [[/\{\{[^}]*\}\}/, "variable"], [/#.*/, "comment"], [/"(?:[^"\\]|\\.)*"?/, "string"], [/\b(?:query|mutation|subscription|fragment|on|true|false|null)\b/, "word"], [/[$@]\w+/, "key"], [/\b\d+(?:\.\d+)?\b/, "number"]],
    script: [[/\/\/.*/, "comment"], [/"(?:[^"\\]|\\.)*"?|'(?:[^'\\]|\\.)*'?|`[^`]*`?/, "string"], [/\b(?:const|let|var|function|return|if|else|for|while|of|in|new|try|catch|throw|true|false|null|undefined|typeof)\b/, "word"], [/\b(?:pm|console|expect)\b/, "key"], [/\b\d+(?:\.\d+)?\b/, "number"]],
    text: [[/\{\{[^}]*\}\}/, "variable"]]
};
RULES.html = RULES.xml;
const COMPILED = {};
for (const name in RULES)
    COMPILED[name] = new RegExp(RULES[name].map(rule => "(" + rule[0].source + ")").join("|"), "g");
// Styled text for one line. Everything that is not a <font> tag is escaped.
function highlight(text, lang, colors) {
    const rules = RULES[lang] ?? RULES.text, regex = COMPILED[lang] ?? COMPILED.text;
    let out = "", at = 0;
    if (text.length > 4000) text = text.slice(0, 4000) + "…";
    regex.lastIndex = 0;
    for (let match; (match = regex.exec(text));) {
        if (!match[0]) { regex.lastIndex++; continue; }
        const rule = rules[match.slice(1).findIndex(group => group !== undefined)];
        out += escape(text.slice(at, match.index)) + '<font color="' + colors[rule[1]] + '">' + escape(match[0]) + "</font>";
        at = match.index + match[0].length;
    }
    return out + escape(text.slice(at));
}
// Rich text for the HTML preview: no scripts, styles, forms or anything that would load from the network.
function safeHtml(text) {
    return text.replace(/<!--[\s\S]*?-->/g, "").replace(/<(script|style|head|iframe|object|svg|template|noscript)\b[\s\S]*?(<\/\1\s*>|$)/gi, "")
        .replace(/<\/?([a-zA-Z][\w-]*)\b[^>]*>?/g, (tag, name) => {
            name = name.toLowerCase();
            return /^(p|div|span|h[1-6]|b|strong|i|em|u|s|code|pre|blockquote|ul|ol|li|table|thead|tbody|tr|td|th|br|hr|a|small|sub|sup|dl|dt|dd|section|article|main|header|footer|center)$/.test(name)
                ? (tag[1] === "/" ? "</" : "<") + name + ">" : "";
        });
}
