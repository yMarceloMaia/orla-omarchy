import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

PanelWindow {
    id: effect
    required property color accent
    property rect windowBox
    property rect iconBox
    property url icon
    required property bool verticalDock
    // The dock's side of the screen, and how a window travels between its place and its icon: "swoop" along a curve,
    // "genie" poured through a funnel, "tilt" falling back into depth, or "fade" without the trip.
    required property string edge
    property string style: "swoop"
    // Genie bends the picture with a shader, which Qt's software renderer does not have.
    readonly property bool genie: style === "genie" && card.GraphicsInfo.api !== GraphicsInfo.Software && pour.status !== ShaderEffect.Error
    readonly property string motion: genie ? "genie" : style === "tilt" || style === "fade" ? style : "swoop"
    readonly property int length: ({genie: restoring ? 440 : 480, tilt: restoring ? 340 : 360, fade: 200})[motion] ?? (restoring ? 300 : 315)
    property string pendingAddress: ""
    property string captureAddress: ""
    property var afterCapture: null
    property bool holdingFrame: false
    signal restoreReady(string address)
    property bool restoring
    property real progress: 0
    // Stays mapped (empty, transparent, no input) while the monitor has no fullscreen window: creating the
    // layer surface at the start of each transition cost its first frames and made the motion stutter.
    property bool armed: false
    visible: armed || tween.running || holdingFrame || afterCapture !== null
    color: "transparent"
    anchors { left: true; right: true; top: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    mask: Region {}
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "orla-window-transition"

    function releaseCommand() {
        const command = afterCapture;
        afterCapture = null;
        deadline.stop();
        if (!command) return;
        holdingFrame = frame.hasContent;
        if (holdingFrame) {
            handoff.command = command;
            handoff.restart();
        } else {
            command();
        }
    }

    function selectSource(address) {
        frame.captureSource = null;
        captureAddress = address;
        frame.captureSource = Hyprland.toplevels.values.find(
            t => String(t.address).replace(/^0x/, "") === address.replace(/^0x/, ""))?.wayland || null;
    }

    function prepare(address, command, geometry) {
        releaseCommand();
        if (tween.running || holdingFrame || handoff.running) {
            command();
            return;
        }
        windowBox = geometry;
        progress = 0;
        restoring = false;
        selectSource(address);
        afterCapture = command;
        if (!frame.captureSource || frame.hasContent) releaseCommand();
        else deadline.restart();
    }

    Timer { id: deadline; interval: 55; onTriggered: effect.releaseCommand() }

    Timer {
        id: handoff
        property var command: null
        interval: 24
        onTriggered: {
            const run = command;
            command = null;
            if (run) run();
            coverTimeout.restart();
        }
    }
    Timer { id: coverTimeout; interval: 350; onTriggered: effect.holdingFrame = false }

    function commitRestore() {
        const address = pendingAddress;
        pendingAddress = "";
        if (address) restoreReady(address);
    }

    function play(windowRect, iconRect, source, restore, address) {
        commitRestore();
        tween.stop();
        coverTimeout.stop();
        holdingFrame = false;
        windowBox = windowRect;
        iconBox = iconRect;
        icon = source;
        restoring = restore;
        if (captureAddress !== address || !frame.hasContent) selectSource(address);
        pendingAddress = restore ? address : "";
        progress = 0;
        tween.start();
    }

    function smoothStep(value) {
        const fraction = Math.min(1, Math.max(0, value));
        return fraction * fraction * (3 - 2 * fraction);
    }

    // The real window needs a moment to be back under the picture of it, however long the effect is.
    onProgressChanged: if (restoring && progress >= Math.max(0, 1 - 138 / length)) commitRestore()
    NumberAnimation {
        id: tween
        target: effect
        property: "progress"
        from: 0; to: 1
        duration: effect.length
        easing.type: Easing.Linear
        onFinished: effect.commitRestore()
    }

    Rectangle {
        id: card
        visible: tween.running || effect.holdingFrame
        readonly property real p: effect.progress
        // t runs from the window to the dock in both coordinate calculations.
        readonly property real travel: effect.restoring ? p / 0.87 : p
        readonly property real easedTravel: effect.smoothStep(travel)
        readonly property real t: effect.restoring ? 1 - easedTravel : easedTravel
        readonly property real alongEdge: effect.motion === "swoop" ? t + 0.28 * t * (1 - t) : t
        readonly property real targetScale: Math.min(effect.iconBox.width / Math.max(1, effect.windowBox.width),
                                                     effect.iconBox.height / Math.max(1, effect.windowBox.height))
        readonly property real factor: effect.motion === "genie" ? 1 : effect.motion === "fade" ? 1 - 0.07 * t : 1 + (targetScale - 1) * t
        // Fading, it only leans towards the dock.
        readonly property real distance: effect.motion === "genie" ? 0 : effect.motion === "fade" ? 0.05 * t : t
        readonly property real distanceAlong: effect.motion === "genie" ? 0 : effect.motion === "fade" ? 0.05 * t : alongEdge
        // Keep the screencopy item at a fixed size during the transition.
        width: effect.windowBox.width
        height: effect.windowBox.height
        transformOrigin: Item.Center
        scale: factor
        // Falls away from the dock's side, and is flat again before it lands.
        transform: Rotation {
            origin.x: card.width / 2
            origin.y: card.height / 2
            axis { x: effect.verticalDock ? 0 : 1; y: effect.verticalDock ? 1 : 0; z: 0 }
            angle: effect.motion !== "tilt" ? 0 : (effect.edge === "bottom" || effect.edge === "right" ? 1 : -1) * 62 * Math.sin(Math.PI * Math.min(1, card.t * 0.9))
        }
        function center(start, end, fraction) { return start + (end - start) * fraction; }
        x: center(effect.windowBox.x + effect.windowBox.width / 2, effect.iconBox.x + effect.iconBox.width / 2,
                  effect.verticalDock ? distance : distanceAlong) - width / 2
        y: center(effect.windowBox.y + effect.windowBox.height / 2, effect.iconBox.y + effect.iconBox.height / 2,
                  effect.verticalDock ? distanceAlong : distance) - height / 2
        radius: Math.min(10, height / 5, width / 5)
        color: frame.hasContent ? "transparent" : Qt.tint("#292d35", Qt.alpha(effect.accent, 0.16))
        opacity: effect.motion === "genie" ? 1 : effect.motion === "fade" ? (effect.restoring ? effect.smoothStep(p / 0.5) * (1 - effect.smoothStep((p - 0.85) / 0.15)) : 1 - easedTravel) : effect.restoring
            ? effect.smoothStep(p / 0.16) * (1 - effect.smoothStep((p - 0.79) / 0.21))
            : 1 - effect.smoothStep((p - 0.78) / 0.22)
        ScreencopyView {
            id: frame
            anchors.fill: parent
            constraintSize: Qt.size(960, 640)
            live: false
            paintCursor: false
            onHasContentChanged: if (hasContent && effect.afterCapture) effect.releaseCommand()
        }
        Image {
            anchors.centerIn: parent
            visible: !frame.hasContent
            width: Math.min(72 / Math.max(0.001, card.factor), parent.width * 0.8, parent.height * 0.8)
            height: width
            source: effect.icon
            sourceSize: Qt.size(144, 144)
            fillMode: Image.PreserveAspectFit
        }
    }
    ShaderEffectSource {
        id: picture
        sourceItem: effect.genie && card.visible ? card : null
        hideSource: effect.genie
        visible: false
    }
    ShaderEffect {
        id: pour
        anchors.fill: parent
        visible: effect.genie && card.visible
        // Restoring, it stays a little longer once it is in place: the window takes over underneath.
        opacity: effect.restoring ? 1 - effect.smoothStep((effect.progress - 0.88) / 0.12) : 1
        readonly property var source: picture
        readonly property real t: effect.restoring ? 1 - Math.min(1, effect.progress / 0.88) : effect.progress
        readonly property real edge: ["bottom", "top", "left", "right"].indexOf(effect.edge)
        readonly property rect box: effect.windowBox
        readonly property rect icon: effect.iconBox
        // Enough rows along the funnel for a smooth curve.
        mesh: GridMesh { resolution: effect.verticalDock ? Qt.size(56, 4) : Qt.size(4, 56) }
        vertexShader: Qt.resolvedUrl("shaders/genie.vert.qsb")
        fragmentShader: Qt.resolvedUrl("shaders/genie.frag.qsb")
    }
}
