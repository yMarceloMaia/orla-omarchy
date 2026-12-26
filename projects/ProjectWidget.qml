import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import "../components"

ToolButton {
    id: tile
    HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
    required property var host
    required property bool monitor
    readonly property bool keepOpen: panel.visible
    implicitHeight: host.edge
    readonly property int dockExtraWidth: host.screenWidth < 1000 ? 0 : 55
    readonly property bool compact: host.vertical || host.compact === true || !dockExtraWidth
    readonly property bool light: host.background.hslLightness > 0.5
    readonly property color tone: monitor ? (light ? "#096958" : "#80d9c3") : (light ? "#5d4ba8" : "#c2afff")
    readonly property var activeRuns: ProjectHub.runs.filter(r => !r.ended)
    readonly property var runsById: {
        const index = {};
        for (const run of ProjectHub.runs)
            index[run.id] = run;
        return index;
    }
    readonly property var recentFailures: {
        const seen = new Set();
        const failures = [];
        const since = Date.now() / 1000 - 300;
        for (const run of ProjectHub.runs) {
            const key = run.project + ":" + run.cmd;
            if (seen.has(key))
                continue;
            seen.add(key);
            if (run.state === "Failed" && run.ended >= since)
                failures.push(run);
            if (failures.length === 5)
                break;
        }
        return failures;
    }
    readonly property real memoryTotal: ProjectHub.projects.reduce((sum, p) => sum + (p.metric?.total || 0), 0)
    readonly property bool partial: ProjectHub.projects.some(p => p.metric?.partial || p.metric?.approxMemory)
    implicitWidth: compact ? host.edge : host.edge + dockExtraWidth
    padding: 5
    readonly property color muted: Qt.alpha(host.ink, 0.69)
    Accessible.name: monitor ? "Project Resources" : "Project Commands"
    contentItem: RowLayout {
        spacing: 5
        ProjectMark {
            monitor: tile.monitor
            tone: tile.tone
            Layout.alignment: Qt.AlignCenter
            Layout.preferredWidth: Math.min(29, tile.host.edge - 10)
            Layout.preferredHeight: Layout.preferredWidth
        }
        ColumnLayout {
            visible: !tile.compact
            Layout.fillWidth: true
            spacing: 0
            Text {
                text: tile.monitor ? "Memory" : "Commands"
                font.pixelSize: 10
                color: tile.muted
            }
            Text {
                text: tile.monitor ? (tile.partial ? "≈" : "") + tile.mem(tile.memoryTotal) : tile.activeRuns.length + " active"
                font.pixelSize: 12
                font.weight: Font.DemiBold
                color: tile.host.ink
            }
        }
    }
    background: TileFace {
        ink: tile.host.ink
        surface: tile.host.background
        tone: tile.tone
        hovered: tile.hovered
        active: panel.visible
        focused: tile.visualFocus
        raised: tile.host.cfg.tileFill === "raised"
        vertical: tile.host.vertical
        leftEdge: tile.host.leftEdge
        topEdge: tile.host.topEdge === true
    }
    onClicked: panel.visible = !panel.visible
    TapHandler {
        enabled: !tile.monitor
        acceptedButtons: Qt.RightButton
        onTapped: tile.showActiveRuns()
    }
    function showActiveRuns() {
        confirmation.close();
        panel.logRun = null;
        panel.mode = "";
        panel.key = "";
        panel.query = "";
        panel.tab = "active";
        panel.visible = true;
        ProjectHub.tick();
    }
    function mem(n) {
        return n >= 1073741824 ? (n / 1073741824).toFixed(1) + " GiB" : Math.round((n || 0) / 1048576) + " MiB";
    }
    function send(data) {
        ProjectHub.error = "";
        ProjectHub.send(Object.assign({
            project: panel.key
        }, data));
    }
    function edit(mode, value) {
        ProjectHub.error = "";
        panel.mode = mode;
        if (mode === "command") {
            const c = JSON.parse(value);
            panel.original = c;
            commandName.text = c.name || "";
            commandArgs.text = JSON.stringify(c.argv || []);
            commandCategory.text = c.category || "";
            commandDescription.text = c.description || "";
            inEnvironment.checked = !!c.environment;
            needsConfirm.checked = c.confirm !== false;
            httpReadiness.text = c.ready?.type === "http" ? c.ready.url : "";
            selectedDependencies = c.depends || [];
            dependencyPicker.visible = false;
            editor.text = JSON.stringify({
                cwd: c.cwd || ".",
                env: c.env || {},
                ready: c.ready?.type !== "http" ? c.ready || null : null,
                shell: c.shell || false,
                capture: c.capture !== false,
                policy: c.policy || (c.category === "compose" ? "shared" : "managed"),
                timeout: c.timeout || 120,
                icon: c.icon || "›"
            }, null, 2);
            advanced.checked = false;
            commandName.forceActiveFocus();
        } else if (mode === "configure") {
            const p = JSON.parse(value);
            projectName.text = p.name;
            composeNames.text = p.compose.join(", ");
            projectName.forceActiveFocus();
        } else {
            if (mode === "add" || mode === "discover") {
                pathField.text = value;
                pathField.forceActiveFocus();
            } else {
                editor.text = value;
                editor.forceActiveFocus();
            }
        }
    }
    function confirm(label, request, code, note) {
        confirmation.question = label;
        confirmation.code = code || "";
        confirmation.note = note || "";
        confirmation.request = Object.assign({project: panel.key}, request);
        confirmation.open();
    }
    property var selectedDependencies: []
    function commandNameFor(project, id) {
        return project?.commands.find(command => command.id === id)?.name || id;
    }
    function projectFor(id) {
        return ProjectHub.projects.find(project => project.id === id);
    }
    // Wall clock for live durations; ticks only while the panel shows something running.
    property real now: Date.now() / 1000
    Timer {
        running: panel.visible && tile.activeRuns.length > 0
        repeat: true
        triggeredOnStart: true
        interval: 1000
        onTriggered: tile.now = Date.now() / 1000
    }
    readonly property color failColor: light ? "#b03a3a" : "#ff9e9e"
    readonly property color readyColor: light ? "#166449" : "#8de5b1"
    readonly property color pendingColor: light ? "#865208" : "#f2c379"
    function runWaiting(run) {
        return run?.state === "Queued" ? (run.deps || []).map(id => runsById[id]).filter(dep =>
            dep && !["Ready", "Completed"].includes(dep.state) && (dep.state !== "Running" || dep.readiness)) : [];
    }
    function runStatus(run) {
        return run.state === "Running" && run.readiness ? "Checking readiness" : runWaiting(run).length ? "Waiting" : run.state;
    }
    function runPending(run) {
        return !!run && !run.ended && ["Queued", "Starting", "Checking readiness", "Waiting"].includes(runStatus(run));
    }
    function runColor(run) {
        if (!run)
            return Qt.alpha(host.ink, 0.3);
        const status = runStatus(run);
        return status === "Failed" ? failColor : status === "Ready" ? readyColor : runPending(run) ? pendingColor
            : status === "Running" ? tone : Qt.alpha(host.ink, status === "Completed" ? 0.5 : 0.34);
    }
    function duration(seconds) {
        const s = Math.max(0, Math.round(seconds));
        if (s < 60)
            return s + "s";
        if (s < 3600)
            return Math.floor(s / 60) + "m " + String(s % 60).padStart(2, "0") + "s";
        return Math.floor(s / 3600) + "h " + String(Math.floor(s % 3600 / 60)).padStart(2, "0") + "m";
    }
    function elapsed(run) {
        return duration((run.ended || now) - run.started);
    }
    function clock(time) {
        const date = new Date(time * 1000);
        return Qt.formatDateTime(date, date.toDateString() === new Date().toDateString() ? "HH:mm" : "d MMM, HH:mm");
    }
    function runResult(run) {
        if (!run.ended)
            return runStatus(run).toLowerCase() + " for " + elapsed(run);
        if (run.state === "Failed")
            return "failed" + (run.code != null ? " with exit code " + run.code : "") + " after " + elapsed(run);
        if (run.state === "Canceled")
            return "stopped after " + elapsed(run);
        return "completed in " + elapsed(run);
    }
    function togglePin(command) {
        send({op: "save", command: Object.assign({}, command, {favorite: !command.favorite})});
    }
    function startEnvironment(project) {
        const commands = project.commands.filter(command => command.environment);
        if (!commands.length)
            return;
        const sequence = commandSequence(project.commands, commands);
        confirm("Start the " + project.name + " environment?", {
            op: "all",
            project: project.id,
            confirmed: true
        }, sequence.map(command => command.argv.join(" ")).join("\n"), "Commands start in this order.");
    }
    function commandSequence(catalog, targets) {
        const visited = new Set();
        const sequence = [];
        function collect(item) {
            if (!item || visited.has(item.id))
                return;
            visited.add(item.id);
            for (const id of item.depends || [])
                collect(catalog.find(c => c.id === id));
            sequence.push(item);
        }
        targets.forEach(collect);
        return sequence;
    }
    function start(project, command) {
        const sequence = commandSequence(project.commands, [command]);
        const data = {
            op: "start",
            project: project.id,
            id: command.id
        };
        if (sequence.some(c => c.confirm !== false)) {
            data.confirmed = true;
            confirm(sequence.length > 1 ? "Run " + command.name + " and what it depends on?" : "Run " + command.name + "?", data,
                    sequence.map(c => c.argv.join(" ")).join("\n"), "In " + project.name);
        } else
            send(data);
    }
    function runAction(run, op) {
        const name = commandNameFor(projectFor(run.project), run.cmd);
        const prompts = {
            stop: ["Stop " + name + "?", "Services it started may be shared with other commands."],
            restart: ["Restart " + name + "?", "Orla stops the current run and starts it again. An open terminal follows the new run."],
            start: ["Run " + name + " again?", ""]
        };
        confirm(prompts[op][0], {op, project: run.project, run: run.id, id: run.cmd, confirmed: true}, "", prompts[op][1]);
    }
    function save() {
        try {
            if (panel.mode === "add" || panel.mode === "discover")
                send({
                    op: panel.mode,
                    path: pathField.text.trim()
                });
            else if (panel.mode === "configure")
                send({
                    op: "configure",
                    name: projectName.text,
                    compose: composeNames.text.split(",").map(n => n.trim()).filter(Boolean)
                });
            else if (panel.mode === "interval") {
                const data = JSON.parse(editor.text);
                if (!Number.isInteger(data.open) || !Number.isInteger(data.closed) || data.open < 2 || data.closed < data.open || data.closed > 600)
                    throw Error("Use 2 to 600 seconds. The closed-panel interval must be at least as long as the open-panel interval.");
                host.savePreference("intervals", {
                    open: data.open,
                    closed: data.closed
                });
                ProjectHub.intervalSeconds = data.open;
                ProjectHub.idleSeconds = data.closed;
            } else {
                const spec = Object.assign({}, panel.original, JSON.parse(editor.text), {
                    name: commandName.text,
                    description: commandDescription.text,
                    category: commandCategory.text,
                    argv: JSON.parse(commandArgs.text),
                    environment: inEnvironment.checked,
                    confirm: needsConfirm.checked,
                    depends: selectedDependencies
                });
                if (httpReadiness.text.trim())
                    spec.ready = {type: "http", url: httpReadiness.text.trim()};
                else if (spec.ready?.type === "http")
                    delete spec.ready;
                if (!spec.ready)
                    delete spec.ready;
                send({
                    op: "save",
                    command: spec
                });
            }
            panel.mode = "";
        } catch (e) {
            ProjectHub.error = e.message;
        }
    }
    function intervals() {
        if (monitor && host) {
            const value = host.preference("intervals", {
                open: 4,
                closed: 30
            });
            if (Number.isInteger(value?.open) && Number.isInteger(value?.closed) && value.open >= 2 && value.closed >= value.open && value.closed <= 600) {
                ProjectHub.intervalSeconds = value.open;
                ProjectHub.idleSeconds = value.closed;
            }
        }
    }
    Component.onCompleted: intervals()
    component T: Label {
        color: tile.host.ink
        textFormat: Text.PlainText
        wrapMode: Text.WrapAnywhere
        Layout.fillWidth: true
    }
    component Field: TextField {
        Layout.fillWidth: true
        color: tile.host.ink
        placeholderTextColor: tile.muted
        background: Rectangle {
            radius: 6
            color: Qt.alpha(tile.host.ink, 0.045)
            border.color: parent.activeFocus ? tile.host.accent : Qt.alpha(tile.host.ink, 0.2)
        }
    }
    component B: Button {
        id: b
        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
        property bool primary: false
        padding: 8
        contentItem: Text {
            text: b.text
            textFormat: Text.PlainText
            font.weight: Font.Medium
            color: b.primary ? tile.tone : tile.host.ink
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 6
            color: Qt.alpha(b.primary ? tile.tone : tile.host.ink, b.hovered ? 0.13 : b.primary ? 0.095 : 0.04)
            border.color: b.visualFocus ? tile.tone : Qt.alpha(b.primary ? tile.tone : tile.host.ink, 0.15)
        }
    }

    component FieldLabel: Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        color: Qt.alpha(tile.host.ink, 0.78)
        font.pixelSize: 12
        font.weight: Font.DemiBold
    }
    component FieldHint: Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        color: tile.muted
        font.pixelSize: 12
        wrapMode: Text.WordWrap
    }
    component Check: CheckBox {
        id: check
        HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
        spacing: 9
        padding: 3
        indicator: Rectangle {
            x: check.leftPadding
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: 16
            implicitHeight: 16
            radius: 4
            color: check.checked ? tile.tone : "transparent"
            border.width: check.checked ? 0 : 1.4
            border.color: check.visualFocus ? tile.tone : Qt.alpha(tile.host.ink, check.hovered ? 0.6 : 0.4)
            LineIcon {
                visible: check.checked
                anchors.centerIn: parent
                width: 12
                height: 12
                name: "check"
                stroke: 2
                color: tile.host.background
            }
        }
        contentItem: Text {
            leftPadding: check.indicator.width + check.spacing
            text: check.text
            textFormat: Text.PlainText
            color: tile.host.ink
            font.pixelSize: 13
            verticalAlignment: Text.AlignVCenter
        }
    }
    component SectionHeading: RowLayout {
        property string title
        property int count
        Layout.fillWidth: true
        Layout.leftMargin: 10
        Layout.bottomMargin: 3
        spacing: 7
        Text {
            text: parent.title
            textFormat: Text.PlainText
            color: Qt.alpha(tile.host.ink, 0.62)
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }
        Text {
            visible: parent.count > 0
            text: parent.count
            color: Qt.alpha(tile.host.ink, 0.36)
            font.pixelSize: 11
            font.weight: Font.Medium
            font.features: { "tnum": 1 }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Qt.alpha(tile.host.ink, 0.08)
        }
    }
    // A status mark: hollow when idle, filled in the run's color, breathing while it starts.
    component StatusDot: Rectangle {
        id: dot
        property var run: null
        readonly property bool shown: !!run && (!run.ended || run.state === "Failed")
        implicitWidth: 8
        implicitHeight: 8
        radius: 4
        color: shown ? tile.runColor(run) : "transparent"
        border.width: shown ? 0 : 1.3
        border.color: Qt.alpha(tile.host.ink, 0.32)
        SequentialAnimation on opacity {
            running: tile.runPending(dot.run) && panel.visible
            loops: Animation.Infinite
            onRunningChanged: if (!running) dot.opacity = 1
            NumberAnimation { to: 0.35; duration: 650; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1; duration: 650; easing.type: Easing.InOutSine }
        }
    }
    // A live run gets a rail in its status color along the row's leading edge.
    component Rail: Rectangle {
        property var run: null
        visible: !!run && !run.ended
        x: 0
        y: 7
        width: 3
        height: parent.height - 14
        radius: 1.5
        color: tile.runColor(run)
    }
    component CommandRow: Rectangle {
        id: row
        required property var project
        required property var cmd
        property var run: null
        readonly property bool active: !!run && !run.ended
        readonly property bool failed: !!run && !!run.ended && run.state === "Failed"
        readonly property string rowKey: (project?.id || "") + ":" + cmd.id
        readonly property bool expanded: panel.expanded === rowKey
        readonly property bool hot: rowHover.hovered || expanded
        Layout.fillWidth: true
        implicitHeight: rowBody.implicitHeight + 10
        radius: 8
        color: expanded ? Qt.alpha(tile.host.ink, 0.055) : rowHover.hovered ? Qt.alpha(tile.host.ink, 0.035) : "transparent"
        HoverHandler { id: rowHover }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: panel.expanded = row.expanded ? "" : row.rowKey
        }
        Rail { run: row.run }
        ColumnLayout {
            id: rowBody
            x: 10
            y: 5
            width: parent.width - 16
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: 28
                spacing: 10
                StatusDot { run: row.run }
                Text {
                    Layout.maximumWidth: rowBody.width * 0.42
                    text: row.cmd.name
                    textFormat: Text.PlainText
                    color: tile.host.ink
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                LineIcon {
                    visible: !!row.cmd.favorite
                    Layout.preferredWidth: 11
                    Layout.preferredHeight: 11
                    name: "pinned"
                    color: Qt.alpha(tile.host.ink, 0.42)
                }
                Text {
                    Layout.fillWidth: true
                    text: (row.cmd.argv || []).join(" ")
                    textFormat: Text.PlainText
                    color: Qt.alpha(tile.host.ink, 0.46)
                    font.family: "monospace"
                    font.pixelSize: 12
                    elide: Text.ElideRight
                }
                Text {
                    visible: row.active || row.failed
                    text: row.active ? tile.runStatus(row.run) + "  " + tile.elapsed(row.run) : "Failed"
                    textFormat: Text.PlainText
                    color: tile.runColor(row.run)
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                }
                IconButton {
                    visible: row.hot && !row.active
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: row.cmd.favorite ? "pinned" : "pin"
                    tip: row.cmd.favorite ? "Unpin" : "Pin to Running tab"
                    onClicked: tile.togglePin(row.cmd)
                }
                IconButton {
                    visible: row.hot && !row.active
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "edit"
                    tip: "Edit"
                    onClicked: tile.edit("command", JSON.stringify(row.cmd, null, 2))
                }
                IconButton {
                    visible: row.active
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "terminal"
                    tip: "Open in terminal"
                    onClicked: panel.openLogsInTerminal(row.run.id)
                }
                IconButton {
                    visible: row.active
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "restart"
                    tip: "Restart"
                    onClicked: tile.runAction(row.run, "restart")
                }
                IconButton {
                    visible: row.active
                    ink: tile.host.ink
                    tone: tile.tone
                    danger: true
                    glyph: "stop"
                    label: "Stop"
                    onClicked: tile.runAction(row.run, "stop")
                }
                IconButton {
                    visible: !row.active
                    ink: tile.host.ink
                    tone: tile.tone
                    primary: true
                    glyph: "play"
                    label: row.hot ? "Run" : ""
                    tip: "Run"
                    onClicked: tile.start(row.project, row.cmd)
                }
            }
            ColumnLayout {
                visible: row.expanded
                Layout.fillWidth: true
                Layout.leftMargin: 18
                Layout.bottomMargin: 6
                spacing: 8
                T {
                    visible: !!row.cmd.description
                    text: row.cmd.description || ""
                    color: Qt.alpha(tile.host.ink, 0.82)
                    wrapMode: Text.WordWrap
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: argvText.implicitHeight + 14
                    radius: 6
                    color: Qt.alpha(tile.host.ink, 0.06)
                    TextEdit {
                        id: argvText
                        x: 10
                        y: 7
                        width: parent.width - 20
                        readOnly: true
                        selectByMouse: true
                        text: (row.cmd.argv || []).join(" ")
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.WrapAnywhere
                        color: tile.host.ink
                        selectionColor: Qt.alpha(tile.tone, 0.35)
                        font.family: "monospace"
                        font.pixelSize: 12
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: [row.cmd.source ? "From " + row.cmd.source : "Added in Orla",
                           row.cmd.cwd && row.cmd.cwd !== "." ? "runs in " + row.cmd.cwd : "",
                           row.cmd.depends?.length ? "starts after " + row.cmd.depends.map(id => tile.commandNameFor(row.project, id)).join(", ") : "",
                           row.cmd.environment ? "part of the environment" : ""].filter(Boolean).join(", ")
                    textFormat: Text.PlainText
                    color: tile.muted
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
                Text {
                    Layout.fillWidth: true
                    text: row.run ? "Last run " + tile.clock(row.run.started) + ", " + tile.runResult(row.run) + "." : "Not run yet."
                    textFormat: Text.PlainText
                    color: row.failed ? tile.failColor : tile.muted
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.preferredHeight: childrenRect.height
                    spacing: 4
                    IconButton {
                        visible: !!row.run
                        ink: tile.host.ink
                        tone: tile.tone
                        glyph: "logs"
                        label: "Logs"
                        onClicked: panel.logPage(row.run)
                    }
                    IconButton {
                        visible: !!row.run
                        ink: tile.host.ink
                        tone: tile.tone
                        glyph: "terminal"
                        label: "Open in terminal"
                        onClicked: panel.openLogsInTerminal(row.run.id)
                    }
                    IconButton {
                        ink: tile.host.ink
                        tone: tile.tone
                        glyph: "edit"
                        label: "Edit"
                        onClicked: tile.edit("command", JSON.stringify(row.cmd, null, 2))
                    }
                    IconButton {
                        ink: tile.host.ink
                        tone: tile.tone
                        glyph: row.cmd.favorite ? "pinned" : "pin"
                        label: row.cmd.favorite ? "Unpin" : "Pin"
                        onClicked: tile.togglePin(row.cmd)
                    }
                    IconButton {
                        visible: row.cmd.id.startsWith("custom:")
                        ink: tile.host.ink
                        tone: tile.tone
                        danger: true
                        glyph: "trash"
                        label: "Delete"
                        onClicked: tile.confirm("Delete " + row.cmd.name + "?", {op: "delete", id: row.cmd.id, project: row.project.id}, "", "Its run history stays available.")
                    }
                }
            }
        }
    }
    component RunRow: Rectangle {
        id: runRow
        required property var run
        property var project: null
        readonly property bool active: !run.ended
        readonly property var waiting: tile.runWaiting(run)
        Layout.fillWidth: true
        implicitHeight: runBody.implicitHeight + 10
        radius: 8
        color: runHover.hovered ? Qt.alpha(tile.host.ink, 0.035) : "transparent"
        HoverHandler { id: runHover }
        Rail { run: runRow.run }
        ColumnLayout {
            id: runBody
            x: 10
            y: 5
            width: parent.width - 16
            spacing: 2
            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: 28
                spacing: 10
                StatusDot { run: runRow.run }
                Text {
                    Layout.maximumWidth: runBody.width * 0.4
                    text: tile.commandNameFor(runRow.project, runRow.run.cmd)
                    textFormat: Text.PlainText
                    color: tile.host.ink
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                Text {
                    text: tile.runStatus(runRow.run)
                    textFormat: Text.PlainText
                    color: tile.runColor(runRow.run)
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.fillWidth: true
                    text: runRow.active ? tile.elapsed(runRow.run)
                        : [runRow.run.code != null && runRow.run.state === "Failed" ? "exit " + runRow.run.code : "", tile.elapsed(runRow.run), tile.clock(runRow.run.started)].filter(Boolean).join("   ")
                    textFormat: Text.PlainText
                    color: tile.muted
                    font.pixelSize: 12
                    font.features: { "tnum": 1 }
                    elide: Text.ElideRight
                }
                IconButton {
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "logs"
                    tip: "Logs"
                    onClicked: panel.logPage(runRow.run)
                }
                IconButton {
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "terminal"
                    tip: "Open in terminal"
                    onClicked: panel.openLogsInTerminal(runRow.run.id)
                }
                IconButton {
                    visible: runRow.active
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "restart"
                    tip: "Restart"
                    onClicked: tile.runAction(runRow.run, "restart")
                }
                IconButton {
                    visible: runRow.active
                    ink: tile.host.ink
                    tone: tile.tone
                    danger: true
                    glyph: "stop"
                    label: "Stop"
                    onClicked: tile.runAction(runRow.run, "stop")
                }
                IconButton {
                    visible: !runRow.active
                    ink: tile.host.ink
                    tone: tile.tone
                    primary: runRow.run.state === "Failed"
                    glyph: "restart"
                    label: "Run again"
                    onClicked: tile.runAction(runRow.run, "start")
                }
            }
            Text {
                visible: runRow.waiting.length > 0
                Layout.leftMargin: 18
                Layout.bottomMargin: 4
                text: "Waiting for " + runRow.waiting.map(dep => tile.commandNameFor(runRow.project, dep.cmd)).join(", ")
                textFormat: Text.PlainText
                color: tile.muted
                font.pixelSize: 12
            }
        }
    }
    PanelWindow {
        id: panel
        visible: false
        readonly property var dock: tile.QsWindow.window
        screen: dock?.screen ?? null
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "orla-project-panel"
        // Mapping a keyboard-interactive layer can pull pointer focus off the dock.
        WlrLayershell.keyboardFocus: acceptsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        property bool acceptsKeyboard: false
        HoverHandler {
            onHoveredChanged: if (hovered && panel.visible)
                panel.acceptsKeyboard = true
        }
        anchors.left: !tile.host.vertical || tile.host.leftEdge
        anchors.right: tile.host.vertical && !tile.host.leftEdge
        anchors.bottom: !tile.host.vertical && !tile.host.topEdge
        anchors.top: tile.host.vertical || tile.host.topEdge
        readonly property point tileCenter: visible && dock ? tile.mapToItem(dock.contentItem, tile.width / 2, tile.height / 2) : Qt.point(0, 0)
        margins.left: tile.host.vertical ? tile.host.extent : Math.max(0, Math.min(tile.host.screenWidth - width, (tile.host.screenWidth - (dock?.width ?? 0)) / 2 + tileCenter.x - width / 2))
        margins.right: tile.host.vertical ? tile.host.extent : 0
        margins.bottom: tile.host.vertical || tile.host.topEdge ? 0 : tile.host.extent
        margins.top: tile.host.vertical ? Math.max(0, Math.min(tile.host.screenHeight - height, (tile.host.screenHeight - (dock?.height ?? 0)) / 2 + tileCenter.y - height / 2)) : tile.host.topEdge ? tile.host.extent : 0
        implicitWidth: Math.min(724, tile.host.screenWidth - 16)
        implicitHeight: Math.min(!mode && !project && tab === "main" && !logRun ? Math.min(620, header.implicitHeight + overview.implicitHeight + (tile.monitor ? 64 : 110) + (ProjectHub.error ? errorLabel.implicitHeight + 10 : 0)) : 620, tile.host.screenHeight - tile.host.extent - 16)
        color: "transparent"
        property string key: ""
        property string mode: ""
        property string tab: "main"
        readonly property bool portsTab: tab === "ports"
        readonly property bool activeTab: tab === "active"
        readonly property bool showingSystemPorts: visible && !tile.monitor && portsTab && !project && !mode && !logRun
        readonly property var ports: (project ? metric.ports : ProjectHub.systemPorts) || []
        property string portQuery: ""
        readonly property var filteredPorts: {
            const query = portQuery.trim().toLowerCase();
            if (!query)
                return ports;
            const terms = query.split(/\s+/);
            return ports.filter(port => {
                const searchable = typeof port === "string" ? port : [port.protocol, port.address, port.port, ...port.owners.map(owner => owner.name + " " + owner.pid)].join(" ");
                const text = searchable.toLowerCase();
                return terms.every(term => text.includes(term));
            });
        }
        onShowingSystemPortsChanged: if (showingSystemPorts)
            ProjectHub.send({
                op: "systemPorts"
            })
        onKeyChanged: {
            tab = "main";
            portQuery = "";
            expanded = "";
        }
        // The command row showing its details ("<project>:<command>"), one at a time.
        property string expanded: ""
        readonly property string subtitle: {
            if (mode)
                return "";
            if (tile.monitor && !project)
                return ProjectHub.projects.length ? ProjectHub.projects.length + (ProjectHub.projects.length === 1 ? " project, " : " projects, ") + (tile.partial ? "about " : "") + tile.mem(tile.memoryTotal) + " attributed RAM" : "";
            if (logRun) {
                const owner = tile.projectFor(logRun.project);
                return (owner?.name || "") + "  ›  " + tile.commandNameFor(owner, logRun.cmd);
            }
            if (project) {
                const home = Quickshell.env("HOME");
                return home && project.path.startsWith(home + "/") ? "~" + project.path.slice(home.length) : project.path;
            }
            const count = ProjectHub.projects.length;
            if (!count)
                return "";
            const commands = ProjectHub.projects.reduce((sum, p) => sum + p.commands.length, 0);
            return count + (count === 1 ? " project, " : " projects, ") + commands + " commands" + (tile.activeRuns.length ? ", " + tile.activeRuns.length + " running" : "");
        }
        readonly property var commandSections: {
            if (tile.monitor || !project || !visible)
                return [];
            const terms = query.trim().toLowerCase().split(/\s+/).filter(Boolean);
            const latest = {};
            for (const run of runs)
                if (!latest[run.cmd])
                    latest[run.cmd] = run;
            const matches = project.commands.filter(c => {
                const text = [c.name, c.category, c.description, ...(c.argv || [])].join(" ").toLowerCase();
                return terms.every(term => text.includes(term));
            });
            const running = matches.filter(c => latest[c.id] && !latest[c.id].ended);
            const rest = matches.filter(c => !running.includes(c));
            const sections = [];
            if (running.length)
                sections.push({title: "Running", items: running});
            const pinned = rest.filter(c => c.favorite);
            if (pinned.length)
                sections.push({title: "Pinned", items: pinned});
            const groups = {};
            for (const c of rest.filter(c => !c.favorite))
                (groups[c.category || "Other"] = groups[c.category || "Other"] || []).push(c);
            for (const name of Object.keys(groups).sort((a, b) => a.localeCompare(b)))
                sections.push({title: name, items: groups[name]});
            return sections.map(section => ({
                title: section.title,
                items: section.items.map(cmd => ({cmd, run: latest[cmd.id] || null}))
            }));
        }
        function scrollToTop() {
            if (scroll.contentItem)
                scroll.contentItem.contentY = scroll.contentItem.originY;
        }
        // Reset again once the new tab is laid out: the first reset can land on the previous tab's geometry.
        onTabChanged: {
            scrollToTop();
            Qt.callLater(scrollToTop);
        }
        property string sortBy: "total"
        property string query: ""
        property var logRun: null
        property string logQuery: ""
        property real returnScrollY: 0
        property var lines: []
        property bool logLoading: false
        property bool followLogTail: false
        property var original: ({})
        property bool counted: false
        readonly property var project: ProjectHub.projects.find(p => p.id === key)
        readonly property var metric: project?.metric || {}
        readonly property var runs: ProjectHub.runs.filter(r => r.project === key)
        readonly property var quickGroups: visible && activeTab ? ProjectHub.projects.map(project => {
            const runs = tile.activeRuns.filter(run => run.project === project.id);
            const failures = tile.recentFailures.filter(run => run.project === project.id);
            const shownCommands = new Set([...runs, ...failures].map(run => run.cmd));
            return {
                project,
                runs,
                failures,
                favorites: project.commands.filter(command => command.favorite && !shownCommands.has(command.id)),
                hasEnvironment: project.commands.some(command => command.environment)
            };
        }).filter(group => group.runs.length || group.failures.length || group.favorites.length || group.hasEnvironment) : []
        function logPage(run) {
            scroll.contentItem.cancelFlick();
            returnScrollY = scroll.contentItem.contentY;
            logRun = run;
            logQuery = "";
            lines = [];
            logLoading = true;
            ProjectHub.error = "";
            requestLogs();
        }
        function openLogsInTerminal(runId) {
            const viewer = decodeURIComponent(Qt.resolvedUrl("log_terminal.py").toString().slice(7));
            Quickshell.execDetached(["xdg-terminal-exec", "--", "python3", viewer, runId]);
        }
        function requestLogs() {
            ProjectHub.send({
                op: "logs",
                project: logRun.project,
                run: logRun.id
            });
        }
        function closeLogs() {
            logRun = null;
            lines = [];
            Qt.callLater(() => {
                if (panel.visible && !panel.logRun) {
                    const view = scroll.contentItem;
                    view.contentY = Math.max(view.originY, Math.min(returnScrollY, view.originY + view.contentHeight - view.height));
                }
            });
        }
        function scrollLogsToEnd() {
            if (logRun && !logQuery.trim())
                logScroll.contentY = Math.max(0, logScroll.contentHeight - logScroll.height);
        }
        onVisibleChanged: {
            if (visible)
                ProjectHub.panelOpened(panel);
            if (counted !== visible) {
                counted = visible;
                ProjectHub.panels += visible ? 1 : -1;
            }
            if (!visible) {
                acceptsKeyboard = false;
                confirmation.close();
                mode = "";
                tab = "main";
                portQuery = "";
                query = "";
                expanded = "";
                logRun = null;
                lines = [];
            }
        }
        Component.onDestruction: if (counted)
            ProjectHub.panels--
        Connections {
            target: ProjectHub
            function onPanelOpened(window) {
                if (panel.visible && window !== panel && window.screen === panel.screen)
                    panel.visible = false;
            }
            function onLogResult(run, lines) {
                if (panel.logRun?.id !== run)
                    return;
                panel.followLogTail = panel.logLoading || logScroll.atYEnd;
                panel.lines = lines;
                panel.logLoading = false;
                if (panel.followLogTail)
                    logTail.restart();
            }
        }
        Timer {
            running: panel.showingSystemPorts
            repeat: true
            interval: ProjectHub.intervalSeconds * 1000
            onTriggered: ProjectHub.send({
                op: "systemPorts"
            })
        }
        Timer {
            running: panel.visible && !!panel.logRun
            repeat: true
            interval: 1500
            onTriggered: panel.requestLogs()
        }
        Timer {
            id: logTail
            // Wait for the log viewport to be laid out before jumping to its end.
            interval: 0
            onTriggered: panel.scrollLogsToEnd()
        }
        GlassSurface {
            id: glassFace
            anchors.fill: parent
            radius: tile.host.panelRadius ?? 14
            ink: tile.host.ink
            background: tile.host.background
            glass: !!tile.host.glass
            glassOpacity: tile.host.glassOpacity ?? 0.72
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 10
            RowLayout {
                id: header
                spacing: 10
                IconButton {
                    visible: !!panel.project || !!panel.mode || !!panel.logRun
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "back"
                    tip: "Back"
                    onClicked: {
                        if (panel.logRun) {
                            panel.closeLogs();
                            return;
                        }
                        if (panel.mode)
                            panel.mode = "";
                        else
                            panel.key = "";
                        panel.query = "";
                    }
                }
                ProjectMark {
                    monitor: tile.monitor
                    tone: tile.tone
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    T {
                        text: panel.logRun ? "Logs" : panel.mode === "command" ? (panel.original.id ? "Edit command" : "New command") : panel.project?.name || (tile.monitor ? "Project Resources" : "Project Commands")
                        font.pixelSize: 18
                        font.weight: Font.DemiBold
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                    T {
                        visible: !!text
                        text: panel.subtitle
                        color: tile.muted
                        font.pixelSize: 12
                        wrapMode: Text.NoWrap
                        elide: Text.ElideMiddle
                    }
                }
                RefreshButton {
                    ink: tile.host.ink
                    busy: ProjectHub.ticking
                    onClicked: {
                        if (panel.logRun)
                            panel.requestLogs();
                        else
                            tile.send(panel.showingSystemPorts ? {
                                op: "systemPorts"
                            } : {
                                op: "refresh",
                                monitor: true,
                                detail: true
                            });
                    }
                }
                IconButton {
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "close"
                    tip: "Close"
                    onClicked: panel.visible = false
                }
            }
            T {
                id: errorLabel
                visible: !!ProjectHub.error
                text: ProjectHub.error
                color: tile.host.accent
            }
            SegmentedTabs {
                visible: !tile.monitor && !panel.mode && !panel.logRun
                ink: tile.host.ink
                tone: tile.tone
                current: panel.tab
                model: panel.project ? [
                    {id: "main", label: "Commands", count: panel.project.commands.length},
                    {id: "history", label: "History", count: panel.runs.length},
                    {id: "ports", label: "Ports"}
                ] : [
                    {id: "main", label: "Projects", count: ProjectHub.projects.length},
                    {id: "active", label: "Running", count: tile.activeRuns.length},
                    {id: "ports", label: "System ports"}
                ]
                onPicked: id => {
                    panel.tab = id;
                    if (id === "ports" && panel.project)
                        ProjectHub.tick();
                }
            }
            RowLayout {
                visible: !!panel.project && !panel.mode && !tile.monitor && panel.tab === "main" && !panel.logRun
                Layout.fillWidth: true
                spacing: 6
                Field {
                    id: commandFilter
                    placeholderText: "Filter by name, script, or category"
                    Accessible.name: "Filter commands"
                    leftPadding: 32
                    text: panel.query
                    onTextEdited: panel.query = text
                    Keys.onEscapePressed: event => {
                        if (!text) {
                            event.accepted = false;
                            return;
                        }
                        panel.query = "";
                    }
                    LineIcon {
                        x: 11
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14
                        height: 14
                        name: "search"
                        color: tile.muted
                    }
                }
                IconButton {
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "plus"
                    label: "New command"
                    onClicked: tile.edit("command", JSON.stringify({name: "", argv: [], category: "custom"}))
                }
                IconButton {
                    id: projectMenuButton
                    ink: tile.host.ink
                    tone: tile.tone
                    glyph: "more"
                    tip: "Project actions"
                    onClicked: projectMenu.open()
                    Menu {
                        id: projectMenu
                        popupType: Popup.Item
                        y: projectMenuButton.height + 4
                        x: projectMenuButton.width - width
                        palette.windowText: tile.host.ink
                        palette.text: tile.host.ink
                        palette.highlightedText: tile.host.ink
                        palette.highlight: Qt.tint(tile.host.background, Qt.alpha(tile.tone, 0.14))
                        background: Rectangle {
                            implicitWidth: 200
                            radius: 9
                            color: tile.host.background
                            border.color: Qt.alpha(tile.host.ink, 0.22)
                        }
                        MenuItem {
                            HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                            text: "Open folder"
                            onTriggered: Qt.openUrlExternally("file://" + panel.project.path.split("/").map(encodeURIComponent).join("/"))
                        }
                        MenuItem {
                            HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                            text: "Rename or link Compose…"
                            onTriggered: tile.edit("configure", JSON.stringify({
                                name: panel.project.name,
                                compose: panel.project.compose
                            }, null, 2))
                        }
                        MenuSeparator {}
                        MenuItem {
                            HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                            text: "Remove project…"
                            onTriggered: tile.confirm("Remove " + panel.project.name + " from Orla?", {op: "remove"}, "",
                                                      "The folder stays on disk, and discovery will not add it back. Stop its running commands first.")
                        }
                    }
                }
            }
            RowLayout {
                visible: !tile.monitor && panel.portsTab && !panel.mode && !panel.logRun
                Layout.fillWidth: true
                Field {
                    id: portFilter
                    placeholderText: panel.project ? "Filter by port or protocol" : "Filter by port, address, protocol, process, or PID"
                    Accessible.name: "Filter ports"
                    text: panel.portQuery
                    onTextEdited: {
                        panel.portQuery = text;
                        scroll.contentItem.contentY = 0;
                    }
                }
                B {
                    visible: !!panel.portQuery
                    text: "×"
                    Accessible.name: "Clear port filter"
                    onClicked: {
                        panel.portQuery = "";
                        portFilter.forceActiveFocus();
                    }
                }
            }
            ScrollView {
                id: scroll
                visible: !panel.logRun
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                clip: true
                ColumnLayout {
                    width: scroll.availableWidth
                    spacing: 8
                    ColumnLayout {
                        id: overview
                        spacing: 10
                        visible: !panel.mode && !panel.project && panel.tab === "main"
                        Layout.fillWidth: true
                        RowLayout {
                            id: summary
                            visible: tile.monitor && ProjectHub.projects.length > 0
                            Layout.fillWidth: true
                            readonly property var metrics: ProjectHub.projects.map(p => p.metric || {})
                            Repeater {
                                model: tile.monitor ? [[(tile.partial ? "≈" : "") + tile.mem(tile.memoryTotal), "Attributed RAM"], [(summary.metrics.some(m => m.cpuPartial) ? "≈" : "") + summary.metrics.reduce((v, m) => v + (m.totalCpu || 0), 0).toFixed(1) + "%", "CPU"], [summary.metrics.reduce((v, m) => v + (m.processes?.length || 0), 0), "Processes"], [summary.metrics.filter(m => m.processes?.length || m.containers?.some(c => c.state === "running")).length, "Active projects"]] : [[ProjectHub.projects.length, "Projects"], [tile.activeRuns.length, "Running"], [ProjectHub.projects.reduce((v, p) => v + p.commands.length, 0), "Commands"]]
                                delegate: ColumnLayout {
                                    required property var modelData
                                    spacing: 1
                                    Layout.fillWidth: true
                                    T {
                                        text: modelData[0]
                                        font.pixelSize: 18
                                        font.weight: Font.DemiBold
                                    }
                                    T {
                                        text: modelData[1]
                                        font.pixelSize: 11
                                        color: tile.muted
                                    }
                                }
                            }
                        }
                        Rectangle {
                            visible: tile.monitor && ProjectHub.projects.length > 0
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: Qt.alpha(tile.host.ink, 0.12)
                        }
                        ColumnLayout {
                            visible: !ProjectHub.projects.length
                            Layout.fillWidth: true
                            Layout.topMargin: 10
                            Layout.bottomMargin: 8
                            spacing: 4
                            T {
                                text: tile.monitor ? "Choose a project to monitor" : "Choose a project folder"
                                font.pixelSize: 17
                                font.weight: Font.DemiBold
                            }
                            T {
                                text: tile.monitor ? "Add a folder to monitor CPU, memory, and processes." : "Orla finds scripts and tasks you can run from here."
                                color: tile.muted
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.preferredHeight: childrenRect.height
                            spacing: 6
                            IconButton {
                                ink: tile.host.ink
                                tone: tile.tone
                                primary: !ProjectHub.projects.length
                                glyph: "plus"
                                label: "Add project folder"
                                onClicked: tile.edit("add", "")
                            }
                            IconButton {
                                ink: tile.host.ink
                                tone: tile.tone
                                glyph: "search"
                                label: "Discover projects in a folder"
                                onClicked: tile.edit("discover", "")
                            }
                            IconButton {
                                visible: tile.monitor
                                ink: tile.host.ink
                                tone: tile.tone
                                glyph: "chevron-down"
                                label: panel.sortBy === "total" ? "Sorted by RAM" : "Sorted by CPU"
                                tip: "Change the sort order"
                                onClicked: panel.sortBy = panel.sortBy === "total" ? "totalCpu" : "total"
                            }
                            IconButton {
                                visible: tile.monitor
                                ink: tile.host.ink
                                tone: tile.tone
                                glyph: "clock"
                                label: "Sampling intervals"
                                onClicked: tile.edit("interval", JSON.stringify({
                                    open: ProjectHub.intervalSeconds,
                                    closed: ProjectHub.idleSeconds
                                }, null, 2))
                            }
                        }
                        Repeater {
                            model: panel.visible && !panel.project && !panel.mode ? [...new Set((ProjectHub.docker?.rows || []).filter(r => r.workingDir).map(r => r.project))].filter(n => !ProjectHub.projects.some(p => p.compose.includes(n))) : []
                            delegate: B {
                                required property string modelData
                                text: "Import Compose project " + modelData
                                onClicked: tile.send({
                                    op: "importDocker",
                                    name: modelData
                                })
                            }
                        }
                        Repeater {
                            model: (panel.visible && !panel.project && !panel.mode ? ProjectHub.projects : []).slice().sort((a, b) => (b.metric?.[panel.sortBy] || 0) - (a.metric?.[panel.sortBy] || 0))
                            delegate: B {
                                required property var modelData
                                Layout.fillWidth: true
                                readonly property var m: modelData.metric || {}
                                readonly property int running: ProjectHub.runs.filter(r => r.project === modelData.id && !r.ended).length
                                text: (m.processes?.length || m.containers?.some(c => c.state === "running") || running ? "●  " : "○  ") + modelData.name + "    " + (m.total !== undefined ? (m.partial || m.approxMemory ? "≈" : "") + tile.mem(m.total) + "   " + (m.cpuPartial ? "≈" : "") + m.totalCpu.toFixed(1) + "%   " + m.processes.length + " processes" : "") + (running ? "   ▶ " + running : "")
                                contentItem: RowLayout {
                                    spacing: 10
                                    Rectangle {
                                        implicitWidth: 8
                                        implicitHeight: 8
                                        radius: 4
                                        color: running || (tile.monitor && (m.processes?.length || m.containers?.some(c => c.state === "running"))) ? tile.tone : Qt.alpha(tile.host.ink, 0.22)
                                    }
                                    T {
                                        text: modelData.name
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideMiddle
                                        wrapMode: Text.NoWrap
                                    }
                                    Text {
                                        color: !tile.monitor && running ? tile.tone : tile.muted
                                        font.pixelSize: 12
                                        font.weight: !tile.monitor && running ? Font.DemiBold : Font.Normal
                                        text: tile.monitor ? (m.partial || m.approxMemory ? "≈" : "") + tile.mem(m.total) + "    " + (m.cpuPartial ? "≈" : "") + (m.totalCpu || 0).toFixed(1) + "%"
                                            : running ? running + " running" : modelData.commands.length + (modelData.commands.length === 1 ? " command" : " commands")
                                    }
                                    Text {
                                        color: tile.muted
                                        text: "›"
                                        font.pixelSize: 18
                                    }
                                }
                                onClicked: {
                                    panel.key = modelData.id;
                                    panel.query = "";
                                }
                                Rectangle {
                                    visible: tile.monitor
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    width: parent.width * Math.min(1, (m.totalCpu || 0) / 100)
                                    height: 2
                                    color: tile.host.accent
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        visible: !panel.mode && !tile.monitor && panel.portsTab
                        Layout.fillWidth: true
                        spacing: 8
                        T {
                            text: panel.project ? "Open ports for this project" : "Ports in use on the system"
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                        }
                        T {
                            visible: !panel.ports.length
                            text: panel.project ? (ProjectHub.ticking ? "Checking ports…" : "No open ports found for this project.") : (ProjectHub.systemPorts === null ? "Checking ports…" : "No TCP or UDP ports found.")
                            color: tile.muted
                        }
                        T {
                            visible: panel.ports.length > 0 && !panel.filteredPorts.length
                            text: "No ports match the filter."
                            color: tile.muted
                        }
                        Repeater {
                            model: panel.visible && parent.visible ? panel.filteredPorts : []
                            delegate: Rectangle {
                                id: port
                                required property var modelData
                                readonly property bool system: typeof modelData !== "string"
                                readonly property bool local: !system && /^(tcp|udp)\//.test(modelData)
                                Layout.fillWidth: true
                                implicitHeight: portRow.implicitHeight + 20
                                radius: 6
                                color: Qt.alpha(tile.host.ink, 0.045)
                                ColumnLayout {
                                    id: portRow
                                    anchors.fill: parent
                                    anchors.margins: 10
                                    spacing: 3
                                    RowLayout {
                                        Layout.fillWidth: true
                                        T {
                                            text: {
                                                if (!port.system)
                                                    return port.local ? port.modelData.slice(4) : port.modelData;
                                                const address = port.modelData.address;
                                                return (address.includes(":") ? "[" + address + "]" : address) + ":" + port.modelData.port;
                                            }
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            text: port.system ? (port.modelData.protocol === "tcp" ? "TCP · Listening" : "UDP · Bound") : port.local ? port.modelData.slice(0, 3).toUpperCase() + " local" : "Docker"
                                            color: tile.muted
                                        }
                                    }
                                    T {
                                        visible: port.system
                                        text: {
                                            if (!port.system)
                                                return "";
                                            const owners = port.modelData.owners;
                                            return owners.length ? owners.map(owner => owner.name + " (PID " + owner.pid + ")").join(" · ") : "Process owner unavailable";
                                        }
                                        color: tile.muted
                                        font.pixelSize: 12
                                    }
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        visible: !!panel.project && !panel.mode && !panel.portsTab
                        Layout.fillWidth: true

                        T {
                            visible: !!panel.project?.error
                            text: panel.project?.error || ""
                        }
                        Flow {
                            visible: tile.monitor
                            Layout.fillWidth: true
                            Layout.preferredHeight: childrenRect.height
                            spacing: 6
                            IconButton {
                                ink: tile.host.ink
                                tone: tile.tone
                                glyph: "folder"
                                label: "Open folder"
                                onClicked: Qt.openUrlExternally("file://" + panel.project.path.split("/").map(encodeURIComponent).join("/"))
                            }
                            IconButton {
                                id: editorButton
                                visible: tile.monitor
                                ink: tile.host.ink
                                tone: tile.tone
                                glyph: "edit"
                                label: "Open in editor"
                                onClicked: editorMenu.open()
                                Menu {
                                    id: editorMenu
                                    popupType: Popup.Item
                                    y: editorButton.height + 4
                                    width: Math.max(editorButton.width, implicitWidth)
                                    palette.windowText: tile.host.ink
                                    palette.text: tile.host.ink
                                    palette.highlightedText: tile.host.ink
                                    palette.highlight: Qt.tint(tile.host.background, Qt.alpha(tile.tone, 0.14))
                                    background: Rectangle {
                                        radius: 8
                                        color: tile.host.background
                                        border.color: Qt.alpha(tile.host.ink, 0.22)
                                    }
                                    Repeater {
                                        model: [
                                            {
                                                name: "Neovim",
                                                id: "nvim"
                                            },
                                            {
                                                name: "VS Code",
                                                id: "code"
                                            },
                                            {
                                                name: "Zed",
                                                id: "zed"
                                            }
                                        ]
                                        delegate: MenuItem {
                                            HoverHandler { enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                                            required property var modelData
                                            text: modelData.name
                                            onTriggered: tile.send({
                                                op: "openEditor",
                                                editor: modelData.id
                                            })
                                        }
                                    }
                                }
                            }
                            IconButton {
                                ink: tile.host.ink
                                tone: tile.tone
                                glyph: "more"
                                label: "Rename or link Compose"
                                onClicked: tile.edit("configure", JSON.stringify({
                                    name: panel.project.name,
                                    compose: panel.project.compose
                                }, null, 2))
                            }
                            IconButton {
                                ink: tile.host.ink
                                tone: tile.tone
                                danger: true
                                glyph: "trash"
                                label: "Remove"
                                onClicked: tile.confirm("Remove " + panel.project.name + " from Orla?", {op: "remove"}, "",
                                                        "The folder stays on disk, and discovery will not add it back. Stop its running commands first.")
                            }
                        }
                        T {
                            visible: tile.monitor
                            text: "Local memory   " + tile.mem(panel.metric.local) + (panel.metric.approxMemory ? " (includes estimated RSS)" : "") + "     Containers   " + tile.mem(panel.metric.containerRam) + (panel.metric.partial ? " (partial)" : "")
                        }
                        Repeater {
                            model: panel.visible && tile.monitor ? ["CPU", "RAM"] : []
                            delegate: RowLayout {
                                required property int index
                                required property string modelData
                                Layout.fillWidth: true
                                T {
                                    Layout.fillWidth: false
                                    Layout.preferredWidth: 100
                                    text: modelData + "   " + (index ? tile.mem(panel.metric.total) : (panel.metric.totalCpu || 0).toFixed(1) + "%")
                                }
                                Trend {
                                    Layout.fillWidth: true
                                    implicitHeight: 35
                                    points: panel.metric.history || []
                                    column: index
                                    ink: tile.tone
                                }
                            }
                        }
                        T {
                            visible: tile.monitor && !!panel.metric.cpuPartial
                            color: tile.muted
                            text: "CPU totals are partial until there are two local samples and Docker metrics."
                        }
                        ProcessTable {
                            Layout.fillWidth: true
                            visible: tile.monitor
                            projectId: panel.key
                            ink: tile.host.ink
                            tone: tile.tone
                            processes: panel.visible && tile.monitor ? panel.metric.processes || [] : []
                        }
                        SectionLabel {
                            visible: tile.monitor
                            Layout.topMargin: 6
                            ink: tile.host.ink
                            title: "Docker"
                            count: panel.metric.containers?.length || 0
                        }
                        T {
                            visible: tile.monitor && !panel.metric.containers?.length
                            text: ProjectHub.docker?.online ? "No containers associated." : "Docker is unavailable or locked."
                            color: tile.muted
                        }
                        Repeater {
                            model: panel.visible && tile.monitor ? panel.metric.containers || [] : []
                            delegate: T {
                                required property var modelData
                                text: modelData.name + "   " + (modelData.service || "") + "   " + modelData.state + "   " + (modelData.health || "") + "   " + (modelData.ram == null ? "RAM unavailable" : tile.mem(modelData.ram))
                            }
                        }
                        T {
                            visible: !!panel.metric.ports?.length && tile.monitor
                            text: "Ports   " + (panel.metric.ports || []).join(", ")
                        }
                        ColumnLayout {
                            id: commandList
                            visible: !tile.monitor && panel.tab === "main"
                            Layout.fillWidth: true
                            spacing: 14
                            ColumnLayout {
                                visible: !panel.commandSections.length
                                Layout.fillWidth: true
                                Layout.topMargin: 18
                                spacing: 6
                                T {
                                    text: panel.query.trim() ? "No commands match “" + panel.query.trim() + "”" : "No commands found"
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                }
                                T {
                                    text: panel.query.trim() ? "Try part of the name, the script it runs, or its category." : "Orla reads package.json scripts, Makefile and justfile targets, Taskfile tasks, and Compose services. You can also add your own."
                                    color: tile.muted
                                    wrapMode: Text.WordWrap
                                }
                                IconButton {
                                    Layout.topMargin: 4
                                    ink: tile.host.ink
                                    tone: tile.tone
                                    primary: true
                                    glyph: panel.query.trim() ? "close" : "plus"
                                    label: panel.query.trim() ? "Clear filter" : "New command"
                                    onClicked: {
                                        if (panel.query.trim()) {
                                            panel.query = "";
                                            commandFilter.forceActiveFocus();
                                        } else
                                            tile.edit("command", JSON.stringify({name: "", argv: [], category: "custom"}));
                                    }
                                }
                            }
                            Repeater {
                                model: commandList.visible ? panel.commandSections : []
                                delegate: ColumnLayout {
                                    id: commandSection
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 1
                                    SectionHeading {
                                        title: commandSection.modelData.title
                                        count: commandSection.modelData.items.length
                                    }
                                    Repeater {
                                        model: commandSection.modelData.items
                                        delegate: CommandRow {
                                            required property var modelData
                                            project: panel.project
                                            cmd: modelData.cmd
                                            run: modelData.run
                                        }
                                    }
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        id: runList
                        visible: !tile.monitor && !panel.mode && (panel.activeTab || (!!panel.project && panel.tab === "history"))
                        Layout.fillWidth: true
                        spacing: 18
                        ColumnLayout {
                            visible: panel.activeTab ? !panel.quickGroups.length : !panel.runs.length
                            Layout.fillWidth: true
                            Layout.topMargin: 18
                            spacing: 6
                            T {
                                text: panel.activeTab ? "Nothing is running" : "No runs yet"
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                            }
                            T {
                                text: panel.activeTab ? "Running commands and recent failures show up here. Pin the commands you use often to start them from this tab."
                                                      : "Runs of this project's commands appear here with their logs. Orla keeps the latest 100 finished runs."
                                color: tile.muted
                                wrapMode: Text.WordWrap
                            }
                        }
                        Repeater {
                            model: !runList.visible || !panel.visible ? [] : panel.activeTab ? panel.quickGroups : [{
                                project: panel.project,
                                runs: panel.runs
                            }]
                            delegate: ColumnLayout {
                                id: runGroup
                                required property var modelData
                                readonly property var group: modelData
                                Layout.fillWidth: true
                                spacing: 1
                                RowLayout {
                                    visible: panel.activeTab
                                    Layout.fillWidth: true
                                    Layout.bottomMargin: 4
                                    spacing: 8
                                    T {
                                        text: runGroup.group.project?.name || ""
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                        wrapMode: Text.NoWrap
                                        elide: Text.ElideRight
                                    }
                                    IconButton {
                                        ink: tile.host.ink
                                        tone: tile.tone
                                        glyph: "chevron"
                                        tip: "Open " + (runGroup.group.project?.name || "project")
                                        onClicked: panel.key = runGroup.group.project.id
                                    }
                                    IconButton {
                                        visible: !!runGroup.group.hasEnvironment
                                        ink: tile.host.ink
                                        tone: tile.tone
                                        primary: true
                                        glyph: "play"
                                        label: "Start environment"
                                        onClicked: tile.startEnvironment(runGroup.group.project)
                                    }
                                }
                                Repeater {
                                    model: [...(runGroup.group.runs || []), ...(runGroup.group.failures || [])]
                                    delegate: RunRow {
                                        required property var modelData
                                        run: modelData
                                        project: runGroup.group.project
                                    }
                                }
                                SectionHeading {
                                    visible: panel.activeTab && !!runGroup.group.favorites?.length
                                    Layout.topMargin: 6
                                    title: "Pinned"
                                    count: runGroup.group.favorites?.length || 0
                                }
                                Repeater {
                                    model: panel.activeTab ? runGroup.group.favorites || [] : []
                                    delegate: CommandRow {
                                        required property var modelData
                                        project: runGroup.group.project
                                        cmd: modelData
                                        run: null
                                    }
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        visible: !!panel.mode
                        Layout.fillWidth: true
                        T {
                            text: ({
                                    add: "Project path",
                                    discover: "Folder containing the projects",
                                    configure: "Name and Compose associations",
                                    interval: "Intervals in seconds",
                                })[panel.mode] || ""
                            visible: !!text
                            font.bold: true
                        }
                        Field {
                            id: projectName
                            visible: panel.mode === "configure"
                            placeholderText: "Project name"
                        }
                        Field {
                            id: composeNames
                            visible: panel.mode === "configure"
                            placeholderText: "Comma-separated Compose projects"
                        }
                        ColumnLayout {
                            visible: panel.mode === "command"
                            Layout.fillWidth: true
                            spacing: 6
                            FieldLabel { text: "Name" }
                            Field {
                                id: commandName
                                placeholderText: "dev server"
                                Accessible.name: "Name"
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 2
                                    spacing: 6
                                    FieldLabel { text: "Description" }
                                    Field {
                                        id: commandDescription
                                        placeholderText: "Optional"
                                        Accessible.name: "Description"
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    spacing: 6
                                    FieldLabel { text: "Group" }
                                    Field {
                                        id: commandCategory
                                        placeholderText: "custom"
                                        Accessible.name: "Group in the command list"
                                    }
                                }
                            }
                            FieldLabel { text: "Command" }
                            Field {
                                id: commandArgs
                                readOnly: !!panel.original.source
                                opacity: readOnly ? 0.7 : 1
                                font.family: "monospace"
                                placeholderText: '["python", "-m", "http.server", "8000"]'
                                Accessible.name: "Command"
                            }
                            FieldHint {
                                text: panel.original.source ? "Discovered in " + panel.original.source + ". Change the script there to change what it runs."
                                                            : "A JSON list: the program, then each argument."
                            }
                            SectionHeading {
                                Layout.topMargin: 12
                                Layout.leftMargin: 0
                                title: "Starting"
                                count: 0
                            }
                            Check {
                                id: needsConfirm
                                text: "Ask before running"
                            }
                            Check {
                                id: inEnvironment
                                text: "Start with the project environment"
                            }
                            FieldLabel {
                                Layout.topMargin: 6
                                text: "Ready when this URL responds"
                            }
                            Field {
                                id: httpReadiness
                                placeholderText: "http://localhost:8000/health"
                                Accessible.name: "Readiness URL"
                            }
                            FieldHint {
                                text: "Optional. Commands that start after this one wait for it. Without a URL, they wait until it is running."
                            }
                            RowLayout {
                                Layout.topMargin: 6
                                spacing: 8
                                IconButton {
                                    ink: tile.host.ink
                                    tone: tile.tone
                                    glyph: dependencyPicker.visible ? "chevron-down" : "chevron"
                                    label: "Start after other commands" + (tile.selectedDependencies.length ? " (" + tile.selectedDependencies.length + ")" : "")
                                    onClicked: dependencyPicker.visible = !dependencyPicker.visible
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: tile.selectedDependencies.length > 0 && !dependencyPicker.visible
                                    text: tile.selectedDependencies.map(id => tile.commandNameFor(panel.project, id)).join(", ")
                                    textFormat: Text.PlainText
                                    color: tile.muted
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }
                            ColumnLayout {
                                id: dependencyPicker
                                visible: false
                                Layout.fillWidth: true
                                Layout.leftMargin: 8
                                spacing: 2
                                Repeater {
                                    model: dependencyPicker.visible && panel.mode === "command" ? (panel.project?.commands || []).filter(command => command.id !== panel.original.id) : []
                                    delegate: Check {
                                        required property var modelData
                                        text: modelData.name
                                        checked: tile.selectedDependencies.includes(modelData.id)
                                        onToggled: {
                                            const id = modelData.id;
                                            tile.selectedDependencies = checked ? [...tile.selectedDependencies, id] : tile.selectedDependencies.filter(value => value !== id);
                                        }
                                    }
                                }
                            }
                            Check {
                                id: advanced
                                Layout.topMargin: 6
                                text: "Show advanced settings (JSON)"
                            }
                        }
                        Field {
                            id: pathField
                            visible: panel.mode === "add" || panel.mode === "discover"
                            placeholderText: "/path/to/projects"
                            selectByMouse: true
                            onAccepted: if (text.trim())
                                tile.save()
                        }
                        TextArea {
                            id: editor
                            Layout.fillWidth: true
                            wrapMode: TextEdit.WrapAnywhere
                            selectByMouse: true
                            visible: panel.mode === "interval" || (panel.mode === "command" && advanced.checked)
                            color: tile.host.ink
                            placeholderText: panel.mode === "add" || panel.mode === "discover" ? "/path/to/projects" : ""
                            background: Rectangle {
                                radius: 6
                                color: Qt.alpha(tile.host.ink, 0.06)
                            }
                        }
                        RowLayout {
                            Layout.topMargin: 6
                            spacing: 6
                            B {
                                text: "Cancel"
                                onClicked: panel.mode = ""
                            }
                            B {
                                primary: true
                                text: panel.mode === "command" ? (panel.original.id ? "Save command" : "Add command") : panel.mode === "add" ? "Add project" : panel.mode === "discover" ? "Discover projects" : "Save"
                                onClicked: tile.save()
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                visible: !!panel.logRun
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    Field {
                        text: panel.logQuery
                        placeholderText: "Search logs"
                        onTextEdited: {
                            panel.logQuery = text;
                            if (text.trim())
                                logScroll.contentY = 0;
                            else {
                                panel.followLogTail = true;
                                logTail.restart();
                            }
                        }
                    }
                    IconButton {
                        ink: tile.host.ink
                        tone: tile.tone
                        glyph: "terminal"
                        label: "Open in terminal"
                        enabled: !!panel.logRun
                        onClicked: panel.openLogsInTerminal(panel.logRun.id)
                    }
                }
                ScrollView {
                    id: logView
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    background: Rectangle {
                        radius: 8
                        color: Qt.alpha(tile.host.ink, 0.045)
                    }
                    Flickable {
                        id: logScroll
                        contentWidth: logView.availableWidth
                        contentHeight: logText.height
                        boundsBehavior: Flickable.StopAtBounds
                        onHeightChanged: if (panel.logRun && panel.followLogTail)
                            logTail.restart()
                        onMovementStarted: panel.followLogTail = false
                        TextEdit {
                            id: logText
                            width: logScroll.contentWidth
                            height: implicitHeight
                            padding: 10
                            readOnly: true
                            selectByMouse: true
                            textFormat: TextEdit.PlainText
                            wrapMode: TextEdit.WrapAnywhere
                            font.family: "monospace"
                            color: tile.host.ink
                            text: {
                                const search = panel.logQuery.trim().toLowerCase();
                                const output = (search ? panel.lines.filter(line => line.toLowerCase().includes(search)) : panel.lines).join("\n");
                                return output || (panel.logLoading ? "Loading logs…" : search ? "No matching log lines." : "No log lines available.");
                            }
                        }
                    }
                }
            }
        }
        Popup {
            id: confirmation
            parent: panel.contentItem
            popupType: Popup.Item
            anchors.centerIn: parent
            width: Math.min(420, parent.width - 24)
            padding: 16
            modal: true
            focus: true
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
            property string question: ""
            property string code: ""
            property string note: ""
            property var request: null
            onClosed: {
                question = "";
                code = "";
                note = "";
                request = null;
            }
            Overlay.modal: Rectangle {
                color: "#55000000"
            }
            background: Rectangle {
                radius: tile.host.panelRadius ?? 12
                color: tile.host.background
                border.color: Qt.alpha(tile.host.ink, 0.22)
            }
            contentItem: ColumnLayout {
                spacing: 10
                T {
                    text: confirmation.question
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }
                T {
                    visible: !!confirmation.note
                    text: confirmation.note
                    color: tile.muted
                    wrapMode: Text.WordWrap
                }
                ScrollView {
                    id: questionView
                    visible: !!confirmation.code
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(questionText.implicitHeight, 168, Math.max(48, panel.height - 140))
                    contentWidth: availableWidth
                    clip: true
                    background: Rectangle {
                        radius: 6
                        color: Qt.alpha(tile.host.ink, 0.06)
                    }
                    T {
                        id: questionText
                        width: questionView.availableWidth
                        padding: 10
                        text: confirmation.code
                        font.family: "monospace"
                        font.pixelSize: 12
                        wrapMode: Text.WrapAnywhere
                    }
                }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    Layout.topMargin: 4
                    B {
                        text: "Cancel"
                        onClicked: confirmation.close()
                    }
                    B {
                        text: ({all: "Start environment", start: "Run", stop: "Stop", restart: "Restart", remove: "Remove project", delete: "Delete command"})[confirmation.request?.op] || "Confirm"
                        primary: true
                        onClicked: {
                            const request = confirmation.request;
                            confirmation.close();
                            if (request)
                                tile.send(request);
                        }
                    }
                }
            }
        }
    }
}
