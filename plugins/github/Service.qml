import QtQuick
import QtCore as Core
import Quickshell
import Quickshell.Io
import "Priority.js" as Priority

Item {
    id: service
    required property var host
    readonly property bool busy: githubFetch.running
    readonly property bool inboxEnabled: host.cfg["plugin.orla.github.config.inbox"] !== false
    property bool initialized: false
    Component.onCompleted: initialized = true
    property bool refreshQueued: false
    function reloadFilters() {
        if (!initialized) return;
        rawActivity = {};
        pushSuggestions = [];
        pushCandidates = [];
        githubBaseline = null;
        if (busy) refreshQueued = true;
        else refresh();
    }
    onInboxEnabledChanged: reloadFilters()
    onExcludedOrgChanged: reloadFilters()
    function refresh() {
        if (busy) { refreshQueued = true; return; }
        githubFetch.running = true;
        scanPushes(true);
    }
    readonly property string pushHelper: decodeURIComponent(Qt.resolvedUrl("pushes.py").toString().slice(7))
    readonly property string excludedOrg: host.cfg.githubExcludedOrg || ""
    property var pushSuggestions: []
    property var pushCandidates: []
    property bool recheckPushes: false
    property bool pendingPushCheck: false
    function scanPushes(force) {
        recheckPushes = recheckPushes || force;
        pushScan.running = true;
    }
    function checkPushes() {
        if (pushCheck.running) {
            pendingPushCheck = true;
            return;
        }
        if (!pushCandidates.length) {
            pushSuggestions = [];
            return;
        }
        pushCheck.command = ["python3", pushHelper, "suggest", excludedOrg, JSON.stringify(pushCandidates)];
        pushCheck.running = true;
    }
    property var rawActivity: ({})
    readonly property var hiddenByAccount: {
        try { return JSON.parse(commentState.hiddenPRs) || {}; }
        catch (_) { return {}; }
    }
    readonly property var hiddenPRs: Array.isArray(hiddenByAccount[rawActivity.login]) ? hiddenByAccount[rawActivity.login] : []
    readonly property var githubData: Priority.partition(rawActivity, hiddenPRs, excludedOrg)
    function toggleHidden(pr) {
        if (!rawActivity.login || !pr.id) return;
        const next = Object.assign({}, hiddenByAccount);
        next[rawActivity.login] = Priority.toggleHidden(hiddenPRs, pr);
        commentState.hiddenPRs = JSON.stringify(next);
    }
    // Keep acknowledgments local to Orla and separate for each GitHub account.
    Core.Settings {
        id: commentState
        location: "file://" + Quickshell.statePath("orla-github.ini")
        property string saved: "{}"
        property string newestFirstAccounts: "[]"
        property string hiddenPRs: "{}"
        property string favorites: "{}"
    }
    readonly property var newestAccounts: {
        try {
            const accounts = JSON.parse(commentState.newestFirstAccounts);
            return Array.isArray(accounts) ? accounts : [];
        } catch (_) { return []; }
    }
    readonly property bool newestFirst: newestAccounts.includes(rawActivity.login)
    function setNewestFirst(enabled) {
        const login = rawActivity.login;
        if (!login || enabled === newestFirst) return;
        commentState.newestFirstAccounts = JSON.stringify(enabled
            ? newestAccounts.concat(login) : newestAccounts.filter(account => account !== login));
    }
    readonly property var pins: {
        try { return JSON.parse(commentState.favorites) || {}; }
        catch (_) { return {}; }
    }
    readonly property var favorites: (Array.isArray(pins[githubData.login]) ? pins[githubData.login] : []).filter(repo =>
        repo.split("/")[0].toLowerCase() !== excludedOrg.toLowerCase())
    function togglePin(repo) {
        if (!githubData.login) return;
        const next = Object.assign({}, pins);
        const old = Array.isArray(next[githubData.login]) ? next[githubData.login] : [];
        next[githubData.login] = old.includes(repo) ? old.filter(value => value !== repo) : [repo].concat(old);
        commentState.favorites = JSON.stringify(next);
    }
    readonly property var seen: {
        try { return JSON.parse(commentState.saved) || {}; }
        catch (_) { return {}; }
    }
    function commentKey(pr) { return githubData.login + "/" + pr.id; }
    function pending(pr) {
        return pr.comments > 0 && seen[commentKey(pr)] !== pr.comments;
    }
    readonly property var pendingRows: (githubData.authored?.rows || []).filter(pr => pending(pr))
    function markSeen(pr) {
        if (!pr.comments || !pending(pr)) return;
        const next = Object.assign({}, seen);
        next[commentKey(pr)] = pr.comments;
        commentState.saved = JSON.stringify(next);
    }
    property var githubBaseline: null
    property double githubSince: 0
    function notifyNew(before, after, label) {
        const ids = new Set(before.map(item => item.id));
        const count = after.filter(item => !ids.has(item.id)).length;
        if (count) Quickshell.execDetached(["notify-send", "--app-name=Orla", "--", "GitHub", label + " · " + count]);
    }
    function updateGithub(result) {
        const previous = githubBaseline;
        const watching = host.cfg.githubAlerts !== false;
        const current = result.alerts;
        const visible = Priority.partition(result, hiddenPRs, excludedOrg);
        const muted = new Set(visible.hidden.rows.map(pr => pr.url));
        if (previous && previous.login === result.login) {
            if (host.cfg["plugin.orla.github.config.checks"])
                notifyNew(previous.authored.rows.filter(Priority.failed), visible.authored.rows.filter(Priority.failed), "PRs needing attention");
            if (host.cfg["plugin.orla.github.config.reviews"])
                notifyNew(previous.reviews.rows, visible.reviews.rows, "New review requests");
            if (host.cfg["plugin.orla.github.config.mentions"] && previous.inbox && !previous.inbox.error && result.inbox && !result.inbox.error) {
                const mentions = group => group.rows.filter(row => ["Mention", "Team mention"].includes(row.reason));
                notifyNew(mentions(previous.inbox), mentions(result.inbox), "New mentions");
            }
        }
        if (watching && previous && previous.login === result.login) {
            for (const [url, pr] of Object.entries(current)) {
                const old = previous.alerts[url];
                if (!old && Date.parse(pr.created) < githubSince) continue;
                const added = pr.count - (old?.count || 0);
                const messages = [];
                if (added > 0) messages.push(added === 1 ? "New comment" : added + " new comments");
                if (pr.merge === "CONFLICTING" && old?.merge !== "CONFLICTING")
                    messages.push("Merge conflict");
                if (pr.merge === "UNKNOWN" && old) pr.merge = old.merge;
                if (messages.length && !muted.has(url))
                    Quickshell.execDetached(["notify-send", "--app-name=Orla", "--", pr.repo + " #" + pr.number, messages.join(" · ")]);
            }
        }
        githubBaseline = result;
        githubSince = Date.now();
        rawActivity = result;
    }
    readonly property bool githubWatching: host.cfg.githubAlerts !== false || !!host.cfg["plugin.orla.github.config.checks"]
        || !!host.cfg["plugin.orla.github.config.reviews"] || !!host.cfg["plugin.orla.github.config.mentions"]
    onGithubWatchingChanged: githubBaseline = null
    property string githubError: ""
    Process {
        id: githubFetch
        command: [host.helper, "github"]
        onExited: if (service.refreshQueued) {
            service.refreshQueued = false;
            Qt.callLater(service.refresh);
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (service.refreshQueued || !text.trim()) return;
                const result = JSON.parse(text);
                service.githubError = result.error || "";
                if (!result.error) service.updateGithub(result);
            }
        }
    }
    Process {
        id: pushScan
        command: ["python3", service.pushHelper, "scan", service.excludedOrg]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!text.trim())
                    return;
                const candidates = JSON.parse(text);
                const changed = JSON.stringify(candidates) !== JSON.stringify(service.pushCandidates);
                if (changed)
                    service.pushCandidates = candidates;
                if (changed || service.recheckPushes) {
                    service.recheckPushes = false;
                    service.checkPushes();
                }
            }
        }
    }
    Process {
        id: pushCheck
        stdout: StdioCollector {
            onStreamFinished: if (text.trim() && !service.pendingPushCheck)
                service.pushSuggestions = JSON.parse(text)
        }
        onExited: if (service.pendingPushCheck) {
            service.pendingPushCheck = false;
            Qt.callLater(service.checkPushes);
        }
    }
    Timer {
        // Opening the panel scans at once; this only keeps the badge on the dock fresh.
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: service.scanPushes(false)
    }
    Timer {
        interval: service.githubWatching ? 300000 : 900000
        running: true
        triggeredOnStart: true
        repeat: true
        onTriggered: service.refresh()
    }
}
