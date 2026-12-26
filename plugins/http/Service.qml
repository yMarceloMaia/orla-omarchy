import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "Model.js" as Model

// The HTTP client's data and its jobs, shared by every monitor.
// Documents live in $XDG_STATE_HOME/orla/http/, one file per workspace, and only the active one is in memory.
// The document is edited in place: `rev` announces changes that alter lists, tabs or names, and `runRev` new results.
Item {
    id: service
    required property var host
    // The engine is a Rust program built on this computer, outside the plugin folder, where any write reloads the shell.
    readonly property string source: decodeURIComponent(Qt.resolvedUrl("engine/Cargo.toml").toString().slice(7))
    readonly property string build: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/orla/http-engine"
    readonly property string engine: build + "/release/orla-http"
    property bool engineReady: false
    property string engineError: ""
    readonly property string directory: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/orla/http"
    property string openOn: ""

    property var index: ({version: 1, active: "", spaces: [], prefs: {}})
    property var doc: null
    property int rev: 0
    property bool loaded: false
    property string error: ""
    property string notice: ""
    property bool noticeIsError: false

    readonly property var spaces: { rev; return index.spaces.slice(); }
    readonly property var prefs: { rev; return Object.assign({historyLimit: 200, historyMb: 20, expanded: false, split: 0.5, vertical: false, sidebar: 250}, index.prefs); }
    readonly property var environment: { rev; return doc?.environments.find(row => row.id === doc.environment) ?? null; }
    readonly property var tabs: { rev; return doc ? doc.tabs.slice() : []; }
    readonly property string tab: { rev; return doc?.tab ?? ""; }
    readonly property var current: { rev; return Model.find(doc, tab); }

    // Results by request id. A run is { running, job, sent, response, events, progress, open }.
    property var runs: ({})
    property int runRev: 0
    property int activeRuns: 0
    property int lastStatus: 0
    property bool lastFailed: false
    property var question: null
    property var history: []
    property bool historyLoaded: false
    property var cookies: []
    property var tools: ({scripts: true, websocket: true})
    property bool keyringMissing: false

    // Credentials typed but not yet in the keyring, and references that may no longer be used.
    property var pendingSecrets: ({})
    property var unsavedSecrets: ({})
    property var dropped: []

    IpcHandler {
        target: "orla-http"
        function toggle(): void {
            const monitor = Hyprland.focusedMonitor?.name || "";
            service.openOn = service.openOn === monitor ? "" : monitor;
        }
        function close(): void {
            service.openOn = "";
        }
    }

    function say(text, isError = false) {
        notice = text ?? "";
        noticeIsError = isError;
        noticeTimer.restart();
    }
    Timer {
        id: noticeTimer
        interval: service.noticeIsError ? 9000 : 4000
        onTriggered: service.notice = ""
    }

    // Engine jobs: one short-lived process each.
    Component {
        id: jobComponent
        Process {
            id: job
            property var payload
            property var onEvent
            property bool finished: false
            command: [service.engine]
            stdinEnabled: true
            // Jobs asked for during a build wait for it.
            running: service.engineReady
            readonly property string broken: service.engineError
            // Later: whoever asked for the job is still waiting for this object.
            onBrokenChanged: if (broken) Qt.callLater(giveUp, broken)
            function giveUp(error) {
                if (!error || finished || running)
                    return;
                finished = true;
                onEvent({type: "failed", error});
                destroy();
            }
            onStarted: {
                write(JSON.stringify(payload) + "\n");
                payload = null;
            }
            stdout: SplitParser {
                onRead: line => {
                    let event;
                    try {
                        event = JSON.parse(line);
                    } catch (_) {
                        return;
                    }
                    if (["response", "result", "confirm", "finished", "failed"].includes(event.type))
                        job.finished = true;
                    job.onEvent(event);
                }
            }
            onExited: {
                if (!finished)
                    onEvent({type: "failed", error: "The HTTP engine stopped before it answered."});
                destroy();
            }
            function cancel() {
                if (!running) {
                    giveUp("Cancelled.");
                    return;
                }
                signal(15);
                killer.start();
            }
            property Timer killer: Timer {
                interval: 3000
                onTriggered: job.signal(9)
            }
        }
    }
    function start(payload, onEvent) {
        if (Object.keys(pendingSecrets).length)
            payload.pendingSecrets = pendingSecrets;
        // The panel is an overlay: it steps aside while a file dialog is open.
        const dialog = !!payload.pick || ["pick", "export", "save"].includes(payload.action);
        if (dialog)
            fileDialogs++;
        return jobComponent.createObject(service, {payload, onEvent: event => {
            if (dialog)
                fileDialogs--;
            onEvent(event);
        }});
    }
    property int fileDialogs: 0
    // For jobs with a single answer. Errors go to the notice line unless a handler takes them.
    function ask(payload, done, failed) {
        return start(payload, event => {
            if (event.error)
                failed ? failed(event.error) : say(event.error, true);
            else
                done?.(event);
        });
    }

    // Cargo decides whether anything changed since the last build; when nothing did, this takes a moment.
    function prepareEngine() {
        engineError = "";
        builder.running = true;
    }
    Process {
        id: builder
        command: ["sh", "-c", 'command -v cargo >/dev/null || { [ -x "$3" ] && exit 0; exit 127; }; exec nice cargo build --release --locked --quiet --color never --manifest-path "$1" --target-dir "$2"',
            "sh", service.source, service.build, service.engine]
        stderr: StdioCollector { id: buildLog }
        onExited: code => {
            if (code === 0)
                service.engineReady = true;
            else
                service.engineError = code === 127 ? "The HTTP engine needs Rust to build itself once. Install it with: sudo pacman -S rust"
                    : "The HTTP engine could not be built. " + (buildLog.text.split("\n").find(line => line.startsWith("error")) ?? "Run cargo build in plugins/http/engine for details.");
        }
    }

    // Saving
    function touch() { saveTimer.restart(); }
    function changed() {
        rev++;
        touch();
    }
    function flush() {
        saveTimer.stop();
        flushSecrets();
        if (!doc)
            return;
        docFile.setText(JSON.stringify(doc) + "\n");
        docFile.waitForJob();
    }
    function saveIndex() {
        indexFile.setText(JSON.stringify(index, null, 1) + "\n");
    }
    function setPref(key, value) {
        index.prefs = Object.assign({}, index.prefs, {[key]: value});
        rev++;
        indexTimer.restart();
    }
    Timer {
        id: saveTimer
        interval: 500
        onTriggered: service.flush()
    }
    Timer {
        id: indexTimer
        interval: 500
        onTriggered: service.saveIndex()
    }
    Component.onDestruction: {
        if (saveTimer.running)
            flush();
        if (indexTimer.running)
            saveIndex();
    }

    // Credentials. The document gets a reference at the first keystroke; the text itself only goes to the keyring.
    function secretText(reference, text) {
        const known = Model.isRef(reference) && reference.slice(8) in pendingSecrets;
        const id = known ? reference.slice(8) : Model.uid(32);
        if (!known)
            drop(reference);
        pendingSecrets[id] = text;
        unsavedSecrets[id] = true;
        secretTimer.restart();
        return "@secret:" + id;
    }
    // What was typed for this reference in this session, or "" when only the keyring knows.
    function typedSecret(reference) {
        return Model.isRef(reference) ? pendingSecrets[reference.slice(8)] ?? "" : "";
    }
    function flushSecrets() {
        secretTimer.stop();
        const ids = Object.keys(unsavedSecrets);
        unsavedSecrets = {};
        for (const id of ids) {
            const value = pendingSecrets[id];
            ask({action: "secret", id, value}, result => {
                if (result.keyring === false && !keyringMissing) {
                    keyringMissing = true;
                    say("No system keyring was found. Credentials are kept in a private file on this computer instead.", true);
                }
                // Typed over meanwhile: the newer text has its own job.
                if (pendingSecrets[id] === value && !(id in unsavedSecrets))
                    delete pendingSecrets[id];
            }, () => say("The credential could not be saved. It works until the shell restarts.", true));
        }
    }
    function reveal(reference, done) {
        const id = String(reference).slice(8);
        if (id in pendingSecrets)
            done(pendingSecrets[id]);
        else
            ask({action: "reveal", id}, result => done(result.value));
    }
    function drop(value) {
        const refs = Model.refsIn(value);
        if (!refs.length)
            return;
        dropped = dropped.concat(refs);
        collectTimer.restart();
    }
    Timer {
        id: secretTimer
        interval: 900
        onTriggered: service.flushSecrets()
    }
    Timer {
        id: collectTimer
        interval: 6000
        onTriggered: {
            service.flush();
            const ids = service.dropped;
            service.dropped = [];
            service.ask({action: "collect", ids});
        }
    }

    // Workspaces
    function syncSpace() {
        const entry = index.spaces.find(row => row.id === doc.id);
        if (entry)
            Object.assign(entry, {name: doc.name, icon: doc.icon, color: doc.color});
        rev++;
        touch();
        indexTimer.restart();
    }
    function adopt(next) {
        flush();
        index.spaces.push({id: next.id, name: next.name, icon: next.icon, color: next.color});
        show(next);
        flush();
    }
    function show(next) {
        stopAll();
        docFile.path = directory + "/workspaces/" + next.id + ".json";
        doc = next;
        index.active = next.id;
        runs = {};
        runRev++;
        history = [];
        historyLoaded = false;
        cookies = [];
        rev++;
        saveIndex();
    }
    function switchTo(id) {
        if (!id || id === doc?.id)
            return;
        flush();
        reader.wanted = id;
        reader.path = "";
        reader.path = directory + "/workspaces/" + id + ".json";
    }
    function addWorkspace(name) {
        const next = Model.workspace(name);
        next.color = Model.COLORS[index.spaces.length % Model.COLORS.length];
        adopt(next);
        openTab("workspace");
    }
    function duplicateWorkspace() {
        adopt(Model.duplicateWorkspace(doc));
    }
    function removeWorkspace() {
        const id = doc.id;
        saveTimer.stop();
        stopAll();
        index.spaces = index.spaces.filter(row => row.id !== id);
        const gone = () => ask({action: "forget", workspaceId: id});
        docFile.path = "";
        doc = null;
        if (index.spaces.length)
            switchTo(index.spaces[0].id);
        else
            adopt(Model.workspace("My workspace"));
        saveIndex();
        gone();
    }
    function setEnvironment(id) {
        doc.environment = id;
        changed();
    }
    function cycleEnvironment() {
        const ids = ["", ...doc.environments.map(row => row.id)];
        setEnvironment(ids[(ids.indexOf(doc.environment) + 1) % ids.length]);
    }
    function addEnvironment(name) {
        const row = Model.environment(name);
        doc.environments.push(row);
        doc.environment = row.id;
        changed();
        openTab("env:" + row.id);
    }
    function removeEnvironment(id) {
        drop(doc.environments.find(row => row.id === id));
        doc.environments = doc.environments.filter(row => row.id !== id);
        if (doc.environment === id)
            doc.environment = "";
        closeTab("env:" + id);
        changed();
    }

    // Tabs
    function openTab(id) {
        if (!Model.tabExists(doc, id))
            return;
        if (!doc.tabs.includes(id)) {
            // An untouched new request gives its place to whatever opens next.
            const blank = Model.find(doc, doc.tab);
            const at = doc.tabs.indexOf(doc.tab);
            if (blank?.draft && !blank.url && !runs[blank.id]) {
                doc.tabs.splice(at, 1, id);
                doc.items = doc.items.filter(item => item !== blank);
            } else {
                doc.tabs.splice(at + 1, 0, id);
            }
        }
        doc.tab = id;
        changed();
    }
    function newRequest(more) {
        const item = Model.request(Object.assign({draft: true}, more));
        doc.items.push(item);
        openTab(item.id);
        return item;
    }
    function closeTab(id) {
        const at = doc.tabs.indexOf(id);
        if (at < 0)
            return;
        stop(id);
        delete runs[id];
        const item = Model.find(doc, id);
        doc.tabs.splice(at, 1);
        if (item?.draft) {
            drop(item);
            doc.items = doc.items.filter(row => row !== item);
        }
        if (!doc.tabs.length)
            newRequest();
        else if (doc.tab === id)
            doc.tab = doc.tabs[Math.min(at, doc.tabs.length - 1)];
        changed();
    }
    function stepTab(by) {
        const at = doc.tabs.indexOf(doc.tab);
        doc.tab = doc.tabs[(at + by + doc.tabs.length) % doc.tabs.length];
        changed();
    }
    function tabInfo(id) {
        const [kind, key] = id.includes(":") ? id.split(":") : [id === "workspace" ? id : "request", id];
        if (kind === "workspace")
            return {title: doc.name, glyph: "sliders"};
        if (kind === "env")
            return {title: doc.environments.find(row => row.id === key)?.name ?? "", glyph: "globe"};
        if (kind === "folder" || kind === "run")
            return {title: key === "all" ? "Run all" : Model.label(Model.find(doc, key)), glyph: kind === "run" ? "play" : "folder"};
        const item = Model.find(doc, id);
        return {title: Model.label(item), badge: Model.badge(item), method: item?.method ?? "", kind: item?.kind ?? "", draft: !!item?.draft};
    }

    // Collections
    function addFolder(name, parent = "") {
        const node = Model.folder(name, parent);
        doc.items.push(node);
        if (parent)
            Model.find(doc, parent).open = true;
        changed();
        return node.id;
    }
    function addRequestTo(parent) {
        const item = Model.request({parent, name: "New request"});
        doc.items.push(item);
        Model.find(doc, parent).open = true;
        openTab(item.id);
    }
    function saveRequest(id, name, parent) {
        const item = Model.find(doc, id);
        item.name = name;
        item.parent = parent;
        delete item.draft;
        // Listed last in its folder.
        doc.items.splice(doc.items.indexOf(item), 1);
        doc.items.push(item);
        changed();
        say("Saved. Later changes save on their own.");
    }
    function rename(id, name) {
        Model.find(doc, id).name = name;
        changed();
    }
    function toggleFolder(id) {
        const node = Model.find(doc, id);
        node.open = node.open === false;
        changed();
    }
    function toggleFavorite(id) {
        const item = Model.find(doc, id);
        item.favorite = !item.favorite;
        changed();
    }
    function duplicate(id) {
        const copy = Model.duplicate(doc, id);
        if (Model.find(doc, copy)?.type === "request")
            openTab(copy);
        changed();
    }
    function remove(id) {
        const gone = Model.branch(doc, id);
        const ids = gone.map(item => item.id);
        doc.items = doc.items.filter(item => !ids.includes(item.id));
        for (const each of ids)
            for (const tab of [each, "folder:" + each, "run:" + each])
                closeTab(tab);
        drop(gone);
        changed();
    }
    function move(id, target, place) {
        if (Model.move(doc, id, target, place))
            changed();
    }

    // Sending
    function context(item) {
        return {workspace: Model.without(doc, ["items", "environments", "tabs", "tab"]), environment, chain: Model.chain(doc, item), historyLimit: prefs.historyLimit, historyMb: prefs.historyMb};
    }
    function update(id, change) {
        runs[id] = Object.assign({events: [], running: false}, runs[id], change);
        runRev++;
    }
    function run(id) { runRev; return runs[id] ?? null; }
    function keepValues(saved, item) {
        for (const row of saved ?? []) {
            const level = row.scope === "environment" ? environment : row.scope === "collection" ? Model.chain(doc, item)[0] : doc;
            drop((level ?? doc).variables?.find(held => held.name === row.name)?.value);
            Model.setVariable(level ?? doc, row.name, row.value, row.secret);
        }
        if (saved?.length)
            changed();
    }
    function failure(error) {
        return {status: 0, reason: "", error, headers: [], cookies: [], redirects: [], tests: [], logs: [], saved: [], warnings: [], text: "", time: 0, size: 0};
    }
    function send(id = tab, confirmed = false) {
        const item = Model.find(doc, id);
        if (!item || item.type !== "request" || runs[id]?.running)
            return;
        if (!item.url && !environment?.baseUrl && !doc.baseUrl) {
            update(id, {response: failure("Enter a URL.")});
            return;
        }
        if (saveTimer.running)
            flush();
        const space = doc.id;
        const started = Date.now();
        const job = start(Object.assign({action: "run", request: item, confirmed}, context(item)), event => {
            if (doc?.id !== space)
                return;
            if (event.type === "sent") {
                update(id, {sent: event});
            } else if (event.type === "open") {
                update(id, {open: true, handshake: event});
            } else if (event.type === "message") {
                queued.push([id, event]);
                eventTimer.start();
            } else if (event.type === "progress") {
                update(id, {progress: event.text});
            } else {
                activeRuns--;
                eventTimer.flush();
                if (event.type === "confirm") {
                    update(id, {running: false, job: null});
                    question = {kind: "send", id, count: 1, method: item.method, environment: event.environment};
                    return;
                }
                const response = event.type === "response" ? event : failure(event.error);
                update(id, {running: false, job: null, open: false, progress: "", response});
                lastStatus = response.status;
                lastFailed = !!response.error || response.status >= 400;
                keepValues(response.saved, item);
                historyLoaded = false;
                if (historyShown)
                    loadHistory();
            }
        });
        activeRuns++;
        update(id, {running: true, job, started, events: [], sent: null, handshake: null, open: false, progress: "", stream: item.kind === "ws" || item.kind === "sse"});
    }
    property var queued: []
    // Streams can be busy: messages reach the interface in batches, and only the latest are kept.
    Timer {
        id: eventTimer
        interval: 60
        function flush() {
            stop();
            const batch = service.queued;
            service.queued = [];
            const grouped = {};
            for (const [id, event] of batch)
                (grouped[id] = grouped[id] || []).push(event);
            for (const id in grouped)
                if (service.runs[id])
                    service.update(id, {events: service.runs[id].events.concat(grouped[id]).slice(-500)});
        }
        onTriggered: flush()
    }
    function stop(id = tab) {
        const run = runs[id];
        if (!run?.running)
            return;
        if (run.open && Model.find(doc, id)?.kind === "ws")
            run.job.write(JSON.stringify({op: "close"}) + "\n");
        else
            run.job.cancel();
    }
    function message(id, text) {
        if (runs[id]?.open)
            runs[id].job.write(JSON.stringify({text}) + "\n");
    }
    function stopAll() {
        for (const id in runs)
            if (runs[id].running)
                runs[id].job.cancel();
        activeRuns = 0;
    }
    // Closing the panel ends streams and collection runs. A plain request finishes on its own, within its timeout.
    function rest() {
        if (!doc)
            return;
        for (const id in runs)
            if (runs[id].running && (runs[id].stream || id.startsWith("run:")))
                runs[id].job.cancel();
        if (saveTimer.running)
            flush();
        flushSecrets();
        question = null;
    }

    // Running a collection
    function runAll(id, options, confirmed = false) {
        const tabId = "run:" + id;
        if (runs[tabId]?.running)
            return;
        const items = Model.sequence(doc, id).filter(item => item.kind === "http" || item.kind === "graphql");
        const steps = items.map(item => ({request: item, chain: Model.chain(doc, item)}));
        if (!steps.length) {
            say("There are no requests to run here.", true);
            return;
        }
        const space = doc.id;
        const job = start(Object.assign({action: "runner", steps, confirmed}, options, context(null)), event => {
            if (doc?.id !== space)
                return;
            if (event.type === "step") {
                const results = runs[tabId].results.slice();
                results[event.index] = event;
                update(tabId, {results});
                keepValues(event.saved, items[event.index]);
                return;
            }
            activeRuns--;
            if (event.type === "confirm")
                question = {kind: "run", id, options, count: event.count, environment: event.environment};
            if (event.type === "failed" || event.error)
                say(event.error, true);
            historyLoaded = false;
            update(tabId, {running: false, job: null, summary: event.type === "finished" ? event : null});
        });
        activeRuns++;
        update(tabId, {running: true, job, results: [], summary: null, items: items.map(item => ({id: item.id, name: Model.label(item), badge: Model.badge(item), method: item.method}))});
    }
    function answer(yes) {
        const asked = question;
        question = null;
        if (yes && asked?.kind === "send")
            send(asked.id, true);
        else if (yes && asked?.kind === "run")
            runAll(asked.id, asked.options, true);
    }

    // History and cookies load when looked at.
    property bool historyShown: false
    function loadHistory() {
        historyLoaded = true;
        historyJob({op: "list"});
    }
    function historyJob(more) {
        const space = doc.id;
        ask(Object.assign({action: "history", workspaceId: space, limit: prefs.historyLimit}, more), result => {
            if (doc?.id === space)
                history = result.rows;
        });
    }
    function fromHistory(id, sendNow) {
        ask({action: "history", op: "get", workspaceId: doc.id, id}, result => {
            const parent = result.entry.request.parent;
            const rest = Model.without(Model.normalizeItem(result.entry.request), ["id", "parent"]);
            if (result.entry.request.bodyOmitted)
                say("The body of this request was too large to keep in the history.", true);
            const item = newRequest(rest);
            // Inheritance follows the folder the request came from, while it exists.
            item.parent = Model.find(doc, parent) ? parent : "";
            if (sendNow)
                send(item.id);
        });
    }
    function cookieJob(more) {
        const space = doc.id;
        ask(Object.assign({action: "cookies", workspaceId: space}, more), result => {
            if (doc?.id === space)
                cookies = result.rows;
        });
    }

    // Bringing in and taking out
    function importFrom(source, into = "") {
        ask(Object.assign({action: "import", workspace: {settings: doc.settings}}, source), result => {
            if (!result.items.length && !result.environments.length && !result.workspace)
                return;
            const items = result.items.map(Model.normalizeItem);
            if (result.single) {
                newRequest(Model.without(items[0], ["id"]));
                say("Imported the cURL command." + (result.ignored.length ? " Ignored: " + result.ignored.join(" ") : ""));
                return;
            }
            if (result.workspace) {
                const rest = Model.without(result.workspace, ["id", "tabs", "tab", "version"]);
                adopt(Model.normalize(Object.assign(Model.workspace("Imported"), rest, {items, environments: result.environments, environment: result.environments[0]?.id ?? "", tabs: []})));
                say("Imported the workspace " + doc.name + ".");
                return;
            }
            for (const item of items)
                if (!item.parent)
                    item.parent = into;
            doc.items.push(...items);
            for (const source of result.environments) {
                const same = doc.environments.find(row => row.name.toLowerCase() === source.name.toLowerCase());
                if (!same)
                    doc.environments.push(Object.assign(Model.environment(source.name), source));
                else
                    for (const row of source.variables ?? [])
                        Model.setVariable(same, row.name, row.value, row.secret);
            }
            changed();
            const count = items.filter(item => item.type === "request").length;
            say(result.kind + ": " + count + (count === 1 ? " request" : " requests") + (result.environments.length ? ", " + result.environments.length + " environments" : "")
                + (items.some(item => item.pre || item.post) ? ". Scripts are off until you turn them on." : "."));
        });
    }
    // what: "workspace", "env:<id>", or the id of a folder or request.
    function exportTo(what, format, credentials) {
        let out;
        if (what === "workspace") {
            out = {name: doc.name, workspace: Model.without(doc, ["items", "environments", "environment", "tabs", "tab", "id"]),
                environments: doc.environments, items: doc.items.filter(item => !item.draft)};
        } else if (what.startsWith("env:")) {
            const env = doc.environments.find(row => row.id === what.slice(4));
            out = {name: env.name, environments: [env], items: []};
        } else {
            const nodes = Model.clone(Model.branch(doc, what));
            nodes.find(node => node.id === what).parent = "";
            out = {name: Model.label(Model.find(doc, what)), items: nodes};
        }
        ask({action: "export", document: out, format, credentials: !!credentials}, result => say(result.message));
    }
    function copy(text) {
        // Through stdin: copied text may hold a credential, and arguments are visible to other programs.
        clipboard.createObject(service, {text});
    }
    Component {
        id: clipboard
        Process {
            property string text
            command: ["wl-copy", "--type", "text/plain;charset=utf-8"]
            stdinEnabled: true
            running: true
            onStarted: {
                write(text);
                stdinEnabled = false;
            }
            onExited: destroy()
        }
    }
    function copyCurl(id, credentials) {
        const item = Model.find(doc, id);
        ask(Object.assign({action: "curl", request: item, credentials: !!credentials}, context(item)), result => {
            copy(result.text);
            say(credentials ? "Copied as cURL, with credentials." : "Copied as cURL. Credentials were left out.");
        });
    }
    function pickFile(done) {
        ask({action: "pick"}, result => { if (result.path) done(result.path); });
    }
    function getToken(item, level) {
        const target = level ? {url: "", auth: level.auth} : item;
        say("Requesting a token…");
        ask(Object.assign({action: "token", request: target}, context(item)), result => { if (result.message) say(result.message); else if (result.text) say(result.text); });
    }

    // Files
    function firstRun() {
        adopt(Model.workspace("My workspace"));
        loaded = true;
    }
    Process {
        id: makeDirectory
        command: ["install", "-d", "-m", "700", service.directory, service.directory + "/workspaces"]
        onExited: indexFile.path = service.directory + "/index.json"
    }
    FileView {
        id: indexFile
        atomicWrites: true
        printErrors: false
        onLoaded: {
            if (service.loaded)
                return;
            try {
                const data = JSON.parse(text());
                data.spaces = data.spaces.filter(row => row?.id && row.name);
                data.prefs = data.prefs ?? {};
                service.index = data;
            } catch (_) {
                // Keep the damaged file for a look, and never write over the workspaces it listed.
                service.error = "Could not read " + path + ". Fix or move it, then restart the shell.";
                return;
            }
            const first = service.index.spaces.find(row => row.id === service.index.active) ?? service.index.spaces[0];
            if (first)
                service.switchTo(first.id);
            else
                service.firstRun();
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound && !service.loaded)
                service.firstRun();
            else if (!service.loaded)
                service.error = "Could not read " + path + ".";
        }
        onSaveFailed: service.say("Could not save the workspace list.", true)
    }
    // Reads a workspace; docFile only ever writes the active one.
    FileView {
        id: reader
        property string wanted: ""
        printErrors: false
        onLoaded: {
            if (!path || !path.endsWith(wanted + ".json") || service.doc?.id === wanted)
                return;
            let next;
            try {
                next = Model.normalize(JSON.parse(text()));
            } catch (_) {
                service.say("That workspace file is damaged: " + path, true);
                if (!service.doc)
                    service.error = "Could not read " + path + ". Fix or move it, then restart the shell.";
                return;
            }
            next.id = wanted;
            service.show(next);
            service.loaded = true;
        }
        onLoadFailed: {
            if (!path)
                return;
            // The file is gone: drop the entry rather than leave a dead one in the list.
            service.index.spaces = service.index.spaces.filter(row => row.id !== wanted);
            const next = service.index.spaces[0];
            if (service.doc)
                service.say("That workspace file is missing.", true);
            else if (next)
                Qt.callLater(service.switchTo, next.id);
            else
                service.firstRun();
            service.rev++;
        }
    }
    FileView {
        id: docFile
        atomicWrites: true
        printErrors: false
        preload: false
        onSaveFailed: service.say("Could not save the workspace to " + path + ".", true)
    }
    Component.onCompleted: {
        makeDirectory.running = true;
        prepareEngine();
    }
}
