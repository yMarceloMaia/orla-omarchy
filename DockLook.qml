import QtQuick
import qs.Commons as Commons

// How a dock looks, worked out from its settings and the theme. Every monitor's dock has one, since each can have settings
// of its own, and one more stands for what they share.
QtObject {
    required property var cfg
    required property var visuals
    // The settings window while it shows this dock's settings: sliders take effect on it before they are let go.
    property var preview: null

    readonly property string dockLayout: cfg.dockLayout || (cfg.islands ? "islands" : "bar")
    readonly property bool islands: dockLayout === "islands"
    readonly property bool launchMotion: !slim && cfg.launchAnimation === true
    readonly property bool slim: dockLayout === "slim"
    readonly property bool omarchyLayout: slim || dockLayout === "omarchy"
    readonly property bool notch: dockLayout === "notch"
    // Capsules side by side: one for the apps, one for the widgets and one for the dock's own buttons.
    readonly property bool segments: dockLayout === "segments"
    readonly property bool flatTiles: segments && cfg.tileFill !== "raised"
    readonly property bool supportsFinish: !islands && !omarchyLayout
    readonly property bool fillEdge: omarchyLayout || notch || (cfg.fillEdge === true && !islands && !segments)
    readonly property bool shelfLayout: dockLayout === "shelf"
    readonly property bool dockDepth: supportsFinish && !notch && cfg.dockDepth === true
    // Below zero it takes from the room around the icons, down to a dock about as thin as they are.
    readonly property int dockExtraThickness: Number.isFinite(cfg.dockExtraThickness)
        ? Math.max(-14, Math.min(40, Math.round(cfg.dockExtraThickness))) : 0
    readonly property bool neon: supportsFinish && cfg.dockFinish === "neon"
    readonly property bool paper: supportsFinish && cfg.dockFinish === "paper"
    readonly property bool glassFinish: supportsFinish && cfg.dockFinish === "glass"
    readonly property color dockBase: neon && !light ? "#181b27" : paper ? (light ? "#f1efe9" : "#34343a") : background
    readonly property color dockInk: omarchyLayout ? Commons.Color.bar.text : neon && !light ? "#eef0f7" : ink
    // Neon glows in the accent, which has to stand out from a dark dock or, in light mode, from a light one.
    readonly property color dockAccent: !neon ? focusAccent : light ? (focusAccent.hslLightness > 0.5 ? Qt.darker(focusAccent, 1.4) : focusAccent)
        : focusAccent.hslLightness < 0.55 ? Qt.lighter(focusAccent, 1.65) : focusAccent
    readonly property color neonEdge: Qt.tint(dockAccent, Qt.alpha("white", light ? 0.12 : 0.36))
    readonly property bool light: cfg.appearance === "light" || (cfg.appearance !== "dark" && (visuals?.mode ? visuals.mode === "light" : Qt.styleHints.colorScheme === Qt.Light))
    readonly property bool motion: !cfg.reduceMotion && visuals?.animations !== false
    readonly property bool useThemePalette: cfg.appearance === "system" || cfg.appearance === visuals?.mode
    readonly property color background: (useThemePalette && visuals?.background) || (light ? "#fafafe" : "#262830")
    readonly property color ink: (useThemePalette && visuals?.foreground) || (light ? "#24252d" : "#f3f3f8")
    readonly property color surface: Qt.alpha(background, cfg.glass ? 0.96 : 1)
    readonly property color focusAccent: visuals?.accent || (light ? "#35589d" : "#96baff")
    readonly property color outline: light ? "#809598a3" : "#70778090"
    readonly property real defaultDockRounding: shelfLayout ? 0 : paper ? 10 : 21
    readonly property real dockRounding: Number.isFinite(cfg.dockRounding)
        ? Math.max(0, Math.min(36, cfg.dockRounding)) : defaultDockRounding
    readonly property real previewDockRounding: preview ? preview.roundingPreview : dockRounding
    readonly property real glassTransparency: Number.isFinite(cfg.glassTransparency) ? Math.max(0, Math.min(100, cfg.glassTransparency)) : 60
    readonly property real previewGlassTransparency: preview ? preview.glassPreviewTransparency : glassTransparency
    readonly property real glassOpacity: 1 - previewGlassTransparency / 100
    // Hyprland skips blur behind nearly invisible pixels, so the glass fill keeps a faint floor even at 100%.
    readonly property real glassFill: Math.max(0.05, glassOpacity)
    // Panels and menus follow the dock's glass unless they have a transparency of their own, and turn to glass
    // only where Hyprland blurs (Omarchy's Windows glass turns blur on). They hold text, so by default they stay
    // a little more solid than the dock.
    readonly property bool panelsFollowDock: !Number.isFinite(cfg.panelGlassTransparency)
    readonly property real followedPanelTransparency: !glassFinish && !cfg.glass ? 0 : 100 * (1 - Math.min(0.94, Math.max(0.55, glassOpacity + 0.22)))
    readonly property real panelGlassTransparency: panelsFollowDock ? followedPanelTransparency : Math.max(0, Math.min(100, cfg.panelGlassTransparency))
    readonly property real previewPanelTransparency: !panelsFollowDock && preview ? preview.panelGlassPreviewTransparency : panelGlassTransparency
    readonly property bool panelGlass: previewPanelTransparency > 0 && !!visuals?.blur
    readonly property real panelGlassFill: Math.max(0.05, 1 - previewPanelTransparency / 100)
    readonly property color glassTop: Qt.tint(background, Qt.alpha(ink, 0.09))
    readonly property color glassBottom: background
    readonly property color glassFace: Qt.darker(background, 1.22)
    readonly property color glassOutline: Qt.alpha(light ? ink : "white", light ? 0.26 : 0.25)
}
